/** Parser CSV rekening koran (murni, tanpa dependensi). Mendukung pemisah , ; tab, kolom Debit/Kredit atau satu kolom Jumlah bertanda. */
export type StatementRow = { date: string; description: string; amount: number; reference?: string };
export type ParseResult = { rows: StatementRow[]; errors: { line: number; message: string }[]; skipped: number };

function tokenize(text: string, delim: string): string[][] {
  const out: string[][] = [];
  let row: string[] = [], cell = "", q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) {
      if (c === '"') { if (text[i + 1] === '"') { cell += '"'; i++; } else q = false; } else cell += c;
    } else if (c === '"') q = true;
    else if (c === delim) { row.push(cell); cell = ""; }
    else if (c === "\n" || c === "\r") {
      if (c === "\r" && text[i + 1] === "\n") i++;
      row.push(cell); cell = ""; out.push(row); row = [];
    } else cell += c;
  }
  if (cell !== "" || row.length) { row.push(cell); out.push(row); }
  return out;
}

export function parseNumber(raw: string): number | null {
  let s = raw.trim();
  if (!s) return null;
  let neg = false;
  if (/^\(.*\)$/.test(s)) { neg = true; s = s.slice(1, -1); }
  s = s.replace(/rp\.?/gi, "").replace(/idr/gi, "").replace(/\s+/g, "");
  if (s.startsWith("-")) { neg = !neg; s = s.slice(1); } else if (s.startsWith("+")) s = s.slice(1);
  if (s.endsWith("-")) { neg = !neg; s = s.slice(0, -1); }
  if (!/^[\d.,]+$/.test(s)) return null;
  const dot = s.lastIndexOf("."), com = s.lastIndexOf(",");
  let n: string;
  if (dot >= 0 && com >= 0) {
    const dec = dot > com ? "." : ",";
    n = s.split(dec === "." ? "," : ".").join("");
    const parts = n.split(dec);
    if (parts.length > 2) return null;
    n = parts.join(".");
  } else if (com >= 0 || dot >= 0) {
    const sep = com >= 0 ? "," : ".";
    const parts = s.split(sep);
    if (parts.length > 2 || (parts.length === 2 && /^\d{3}$/.test(parts[1]) && /^\d{1,3}$/.test(parts[0]))) n = parts.join("");
    else n = parts.join(".");
    if (parts.length > 2 && !parts.slice(1).every((p) => /^\d{3}$/.test(p))) return null;
  } else n = s;
  const v = Number(n);
  if (!Number.isFinite(v)) return null;
  return Math.round((neg ? -v : v) * 100) / 100;
}

export function parseDate(raw: string): string | null {
  const s = raw.trim().replace(/\s+\d{1,2}:\d{2}(:\d{2})?.*$/, "");
  let y: number, m: number, d: number, x: RegExpMatchArray | null;
  if ((x = s.match(/^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$/))) { y = +x[1]; m = +x[2]; d = +x[3]; }
  else if ((x = s.match(/^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})$/))) { d = +x[1]; m = +x[2]; y = +x[3] < 100 ? 2000 + +x[3] : +x[3]; }
  else return null;
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== m - 1 || dt.getUTCDate() !== d) return null;
  return `${String(y).padStart(4, "0")}-${String(m).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

const norm = (h: string) => h.toLowerCase().replace(/[^a-z/ ]/g, "").trim();
function role(h: string): "date" | "desc" | "ref" | "debit" | "credit" | "amount" | "type" | null {
  const n = norm(h);
  if (/^(tanggal|tgl|date|tanggal transaksi|posting date|value date)/.test(n)) return "date";
  if (/^(db\/cr|d\/k|dk|tipe|type|jenis|cr\/db)$/.test(n)) return "type";
  if (/(keterangan|deskripsi|uraian|description|remark|narasi|berita|detail)/.test(n)) return "desc";
  if (/(^|\s)(ref|referensi|reference|no ref|nomor ref)/.test(n)) return "ref";
  if (/(debit|debet|keluar|withdraw|db$)/.test(n)) return "debit";
  if (/(kredit|credit|masuk|deposit|cr$)/.test(n)) return "credit";
  if (/(jumlah|amount|nominal|mutasi)/.test(n)) return "amount";
  return null;
}

export function parseBankCsv(input: string): ParseResult {
  const text = input.replace(/^﻿/, "");
  const firstLine = text.split(/\r?\n/).find((l) => l.trim()) ?? "";
  const delim = [";", "\t", ","].map((d) => [d, firstLine.split(d).length] as const).sort((a, b) => b[1] - a[1])[0][0];
  const table = tokenize(text, delim).map((r, i) => ({ r, line: i + 1 })).filter((x) => x.r.some((c) => c.trim() !== ""));
  const res: ParseResult = { rows: [], errors: [], skipped: 0 };
  if (table.length === 0) { res.errors.push({ line: 0, message: "File kosong." }); return res; }
  const head = table[0].r.map(role);
  const idx = (k: string) => head.indexOf(k as never);
  const iDate = idx("date"), iDesc = idx("desc"), iRef = idx("ref"), iDeb = idx("debit"), iCre = idx("credit"), iAmt = idx("amount"), iTyp = idx("type");
  if (iDate < 0) res.errors.push({ line: 1, message: "Kolom tanggal tidak ditemukan (judul kolom: Tanggal / Date)." });
  if (iDesc < 0) res.errors.push({ line: 1, message: "Kolom keterangan tidak ditemukan (judul kolom: Keterangan / Deskripsi / Description)." });
  if (iAmt < 0 && (iDeb < 0 || iCre < 0)) res.errors.push({ line: 1, message: "Kolom jumlah tidak ditemukan: gunakan satu kolom Jumlah, atau dua kolom Debit dan Kredit." });
  if (res.errors.length) return res;
  for (const { r, line } of table.slice(1)) {
    const date = parseDate(r[iDate] ?? "");
    if (!date) { res.errors.push({ line, message: `Tanggal tidak dikenali: "${(r[iDate] ?? "").trim()}"` }); continue; }
    let amount: number | null;
    if (iDeb >= 0 && iCre >= 0 && iAmt < 0) {
      const dv = (r[iDeb] ?? "").trim() ? parseNumber(r[iDeb]) : 0, cv = (r[iCre] ?? "").trim() ? parseNumber(r[iCre]) : 0;
      if (dv === null || cv === null) { res.errors.push({ line, message: "Jumlah debit/kredit tidak valid." }); continue; }
      amount = Math.round((Math.abs(cv) - Math.abs(dv)) * 100) / 100;
    } else {
      let cell = (r[iAmt] ?? "").trim();
      let sign = 1;
      const suffix = cell.match(/\s*(CR|DB|DR|D|K|CREDIT|DEBIT)$/i);
      if (suffix) { sign = /^(CR|K|CREDIT)$/i.test(suffix[1]) ? 1 : -1; cell = cell.slice(0, suffix.index).trim(); }
      let v = parseNumber(cell);
      if (v === null) { res.errors.push({ line, message: `Jumlah tidak valid: "${(r[iAmt] ?? "").trim()}"` }); continue; }
      if (suffix) v = Math.abs(v) * sign;
      else if (iTyp >= 0) {
        const t = (r[iTyp] ?? "").trim().toUpperCase();
        if (/^(DB|DR|D|DEBIT|DEBET)$/.test(t)) v = -Math.abs(v); else if (/^(CR|K|CREDIT|KREDIT)$/.test(t)) v = Math.abs(v);
      }
      amount = v;
    }
    if (amount === 0 || amount === null) { res.skipped++; continue; }
    const description = ((r[iDesc] ?? "").trim() || "(tanpa keterangan)").slice(0, 200);
    const reference = iRef >= 0 ? (r[iRef] ?? "").trim().slice(0, 80) || undefined : undefined;
    res.rows.push({ date, description, amount, ...(reference ? { reference } : {}) });
  }
  if (res.rows.length > 500) res.errors.push({ line: 0, message: `Maksimum 500 mutasi per impor (file berisi ${res.rows.length}). Pecah file per bulan.` });
  return res;
}
