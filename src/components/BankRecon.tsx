"use client";
import { useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { supabaseBrowser } from "@/lib/supabase/client";
import { friendlyError } from "@/lib/friendly";
import { toast } from "@/lib/toast";
import { formatIDR, toCents } from "@/lib/accounting/money";
import { fmtDate, todayJakarta } from "@/lib/format";
import { parseBankCsv, parseNumber, type ParseResult } from "@/lib/bank-csv";
import { RichTable } from "@/components/ui/rich-table";
import { Badge } from "@/components/ui";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { useConfirm } from "@/components/ui/confirm-dialog";

export type StmtLine = { id: string; date: string; description: string; reference: string | null; amount: number; matchedLabel: string | null };
export type OpenBook = { line_id: string; number: string; date: string; description: string; amount: number };
export type CounterAcc = { id: string; label: string };
const rp = (n: number) => formatIDR(toCents(n));
const signed = (n: number) => `${n >= 0 ? "+" : "−"} ${rp(Math.abs(n))}`;

/** Pembungkus panggilan RPC: tampilkan galat ramah, segarkan halaman bila berhasil. */
function useRpc() {
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);
  async function call<T = unknown>(key: string, fn: string, args: Record<string, unknown>, okMsg?: string): Promise<{ ok: boolean; data?: T }> {
    setBusy(key);
    const { data, error } = await supabaseBrowser().rpc(fn, args);
    setBusy(null);
    if (error) { toast(friendlyError(error.message), "err"); return { ok: false }; }
    if (okMsg) toast(okMsg);
    router.refresh();
    return { ok: true, data: data as T };
  }
  return { busy, call };
}

export function ImportPanel({ businessId, cashId }: { businessId: string; cashId: string }) {
  const { busy, call } = useRpc();
  const [text, setText] = useState("");
  const [res, setRes] = useState<ParseResult | null>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  function analyse(t: string) { setText(t); setRes(t.trim() ? parseBankCsv(t) : null); }
  async function onFile(f: File | undefined) {
    if (!f) return;
    if (f.size > 1_000_000) { toast("File terlalu besar (maks. 1 MB). Pecah per bulan.", "err"); return; }
    analyse(await f.text());
  }
  async function submit() {
    if (!res || res.errors.length || res.rows.length === 0) return;
    const r = await call<number>("import", "import_statement_lines", {
      p_business: businessId, p_cash: cashId,
      p_lines: res.rows.map((x) => ({ date: x.date, description: x.description, amount: x.amount, reference: x.reference ?? null })),
    }, `${res.rows.length} mutasi diimpor.`);
    if (r.ok) { setText(""); setRes(null); if (fileRef.current) fileRef.current.value = ""; }
  }
  const total = res?.rows.reduce((s, x) => s + x.amount, 0) ?? 0;
  return (
    <div className="form">
      <label className="field"><span>File CSV rekening koran</span>
        <input ref={fileRef} type="file" accept=".csv,.txt,text/csv,text/plain" onChange={(e) => onFile(e.target.files?.[0])} />
      </label>
      <label className="field"><span>Atau tempel isi CSV</span>
        <textarea rows={4} value={text} onChange={(e) => analyse(e.target.value)} placeholder={"Tanggal;Keterangan;Debit;Kredit\n01/12/2026;TRSF MASUK;;1.000.000"} spellCheck={false} />
      </label>
      <small className="hint">Kolom yang dikenali: Tanggal, Keterangan, lalu Debit &amp; Kredit, atau satu kolom Jumlah (negatif = uang keluar). Maksimum 500 baris per impor. Mutasi yang sama bisa terimpor dua kali jika file diimpor ulang, jadi periksa daftar sebelum mengimpor lagi.</small>
      {res && res.errors.length > 0 && (
        <div className="alert err" role="alert">
          {res.errors.slice(0, 5).map((e, i) => <div key={i}>{e.line ? `Baris ${e.line}: ` : ""}{e.message}</div>)}
          {res.errors.length > 5 && <div>…dan {res.errors.length - 5} masalah lain. Perbaiki file lalu coba lagi.</div>}
        </div>
      )}
      {res && res.errors.length === 0 && res.rows.length > 0 && (
        <div className="alert ok" role="status">{res.rows.length} mutasi siap diimpor · bersih {signed(total)}{res.skipped ? ` · ${res.skipped} baris bernilai nol dilewati` : ""}</div>
      )}
      <Button onClick={submit} disabled={!!busy || !res || res.errors.length > 0 || res.rows.length === 0}>{busy === "import" ? "Mengimpor…" : "Impor mutasi"}</Button>
    </div>
  );
}

export function AutoMatchButton({ businessId, cashId, disabled }: { businessId: string; cashId: string; disabled?: boolean }) {
  const { busy, call } = useRpc();
  const [days, setDays] = useState(3);
  return (
    <div className="flex flex-wrap items-center gap-2">
      <label className="flex items-center gap-2 text-sm">Selisih tanggal maks.
        <select value={days} onChange={(e) => setDays(Number(e.target.value))} aria-label="Selisih tanggal maksimum">
          {[0, 1, 3, 5, 7].map((d) => <option key={d} value={d}>{d} hari</option>)}
        </select>
      </label>
      <Button variant="secondary" disabled={disabled || !!busy} onClick={async () => {
        const r = await call<number>("auto", "auto_match_statement", { p_business: businessId, p_cash: cashId, p_days: days });
        if (r.ok) toast(r.data ? `${r.data} mutasi dicocokkan otomatis.` : "Tidak ada pasangan tunggal yang bisa dicocokkan otomatis.");
      }}>{busy === "auto" ? "Mencocokkan…" : "Cocokkan otomatis"}</Button>
    </div>
  );
}

function LineActions({ line, candidates, counters }: { line: StmtLine; candidates: OpenBook[]; counters: CounterAcc[] }) {
  const { busy, call } = useRpc();
  const [ask, dialog] = useConfirm();
  const [pick, setPick] = useState("");
  const [open, setOpen] = useState(false);
  const [acc, setAcc] = useState("");
  const [desc, setDesc] = useState("");
  const same = candidates.filter((c) => toCents(c.amount) === toCents(line.amount));

  if (line.matchedLabel) {
    return (
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone="pos">Cocok · {line.matchedLabel}</Badge>
        <Button size="sm" variant="ghost" disabled={!!busy} onClick={() => call("un" + line.id, "unmatch_statement_line", { p_line: line.id }, "Pencocokan dilepas.")}>Lepas</Button>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center gap-2">
      {same.length > 0 && (
        <>
          <select aria-label="Pilih transaksi di buku" value={pick} onChange={(e) => setPick(e.target.value)}>
            <option value="">Pilih transaksi buku…</option>
            {same.map((c) => <option key={c.line_id} value={c.line_id}>{fmtDate(c.date)} · {c.number} · {c.description}</option>)}
          </select>
          <Button size="sm" disabled={!pick || !!busy} onClick={() => call("m" + line.id, "match_statement_line", { p_line: line.id, p_journal_line: pick }, "Dicocokkan.")}>Cocokkan</Button>
        </>
      )}
      <Button size="sm" variant="secondary" disabled={!!busy} onClick={() => { setDesc(line.description); setOpen(true); }}>Buat jurnal</Button>
      <Button size="sm" variant="ghost" disabled={!!busy} onClick={async () => {
        if (await ask({ title: "Hapus mutasi ini?", description: `${line.description} (${signed(line.amount)}) dihapus dari daftar rekening koran. Jurnal tidak terpengaruh.`, confirmLabel: "Hapus", destructive: true }))
          call("d" + line.id, "delete_statement_line", { p_line: line.id }, "Mutasi dihapus.");
      }}>Hapus</Button>
      {dialog}
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>Buat jurnal dari mutasi</DialogTitle>
            <DialogDescription>{fmtDate(line.date)} · {signed(line.amount)}. Jurnal diposting ke rekening ini dan akun lawan yang Anda pilih, lalu mutasi otomatis dicocokkan.</DialogDescription>
          </DialogHeader>
          <div className="form">
            <label className="field"><span>{line.amount < 0 ? "Akun beban / lawan (didebit)" : "Akun pendapatan / lawan (dikredit)"}</span>
              <select value={acc} onChange={(e) => setAcc(e.target.value)}>
                <option value="">Pilih akun…</option>
                {counters.map((a) => <option key={a.id} value={a.id}>{a.label}</option>)}
              </select>
            </label>
            <label className="field"><span>Keterangan jurnal</span><input value={desc} maxLength={150} onChange={(e) => setDesc(e.target.value)} /></label>
          </div>
          <DialogFooter>
            <Button variant="secondary" onClick={() => setOpen(false)}>Batal</Button>
            <Button disabled={!acc || !!busy} onClick={async () => {
              const r = await call("p" + line.id, "post_statement_item", { p_line: line.id, p_account: acc, p_description: desc }, "Jurnal dibuat dan dicocokkan.");
              if (r.ok) setOpen(false);
            }}>{busy === "p" + line.id ? "Memposting…" : "Posting jurnal"}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}

export function StatementTable({ lines, ledger, counters }: { lines: StmtLine[]; ledger: OpenBook[]; counters: CounterAcc[] }) {
  return (
    <RichTable
      pageSize={20}
      columns={[
        { id: "date", header: "Tanggal", sortable: true }, { id: "desc", header: "Keterangan", title: true },
        { id: "amt", header: "Jumlah", align: "right", sortable: true }, { id: "act", header: "Tindakan", action: true },
      ]}
      rows={lines.map((l) => ({
        id: l.id,
        sort: { date: l.date, amt: l.amount },
        cells: {
          date: <span className="whitespace-nowrap">{fmtDate(l.date)}</span>,
          desc: <span>{l.description}{l.reference ? <small className="sub"> · {l.reference}</small> : null}</span>,
          amt: <Badge tone={l.amount >= 0 ? "pos" : "neg"}>{signed(l.amount)}</Badge>,
          act: <LineActions line={l} candidates={ledger} counters={counters} />,
        },
      }))}
    />
  );
}

type Preview = { ledger_balance: number; bank_only: number; book_only: number; residual: number };
export function CompletePanel({ businessId, cashId, lastDate, unmatched }: { businessId: string; cashId: string; lastDate: string | null; unmatched: number }) {
  const { busy, call } = useRpc();
  const [ask, dialog] = useConfirm();
  const [date, setDate] = useState(todayJakarta());
  const [bal, setBal] = useState("");
  const [notes, setNotes] = useState("");
  const [pv, setPv] = useState<Preview | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const parsed = useMemo(() => (bal.trim() ? parseNumber(bal) : null), [bal]);

  useEffect(() => {
    setPv(null); setErr(null);
    if (parsed === null || !date) return;
    let alive = true;
    const t = setTimeout(async () => {
      const { data, error } = await supabaseBrowser().rpc("bank_recon_preview", { p_business: businessId, p_cash: cashId, p_date: date, p_statement_balance: parsed });
      if (!alive) return;
      if (error) { setErr(friendlyError(error.message)); return; }
      const row = (Array.isArray(data) ? data[0] : data) as Preview | undefined;
      if (row) setPv({ ledger_balance: Number(row.ledger_balance), bank_only: Number(row.bank_only), book_only: Number(row.book_only), residual: Number(row.residual) });
    }, 350);
    return () => { alive = false; clearTimeout(t); };
  }, [parsed, date, businessId, cashId, unmatched]);

  const balanced = pv !== null && toCents(pv.residual) === 0;
  const canSubmit = pv !== null && parsed !== null && (balanced || notes.trim().length > 0);
  return (
    <div className="form">
      <div className="grid-2">
        <label className="field"><span>Tanggal rekening koran</span><input type="date" value={date} max={todayJakarta()} min={lastDate ?? undefined} onChange={(e) => setDate(e.target.value)} /></label>
        <label className="field"><span>Saldo akhir menurut bank</span><input inputMode="decimal" value={bal} onChange={(e) => setBal(e.target.value)} placeholder="Mis. 12.500.000" autoComplete="off" /></label>
      </div>
      {lastDate && <small className="hint">Rekonsiliasi terakhir: {fmtDate(lastDate)}. Tanggal baru harus setelahnya.</small>}
      {bal.trim() && parsed === null && <div className="alert err" role="alert">Saldo tidak dapat dibaca. Tulis angka saja, mis. 12500000 atau 12.500.000,50.</div>}
      {err && <div className="alert err" role="alert">{err}</div>}
      {pv && parsed !== null && (
        <dl className="recon-sum" aria-live="polite">
          <div><dt>Saldo menurut buku</dt><dd>{rp(pv.ledger_balance)}</dd></div>
          <div><dt>+ Mutasi bank belum di buku</dt><dd>{signed(pv.bank_only)}</dd></div>
          <div><dt>− Transaksi buku belum di bank</dt><dd>{signed(pv.book_only)}</dd></div>
          <div><dt>Saldo bank yang dijelaskan</dt><dd>{rp(pv.ledger_balance + pv.bank_only - pv.book_only)}</dd></div>
          <div><dt>Saldo menurut bank</dt><dd>{rp(parsed)}</dd></div>
          <div className={balanced ? "ok" : "bad"}><dt>Selisih belum terjelaskan</dt><dd>{balanced ? "Rp 0 · seimbang" : signed(pv.residual)}</dd></div>
        </dl>
      )}
      {pv && !balanced && (
        <label className="field"><span>Catatan (wajib bila masih ada selisih)</span>
          <textarea rows={2} maxLength={500} value={notes} onChange={(e) => setNotes(e.target.value)} placeholder="Jelaskan penyebab selisih yang tersisa" />
        </label>
      )}
      <Button disabled={!canSubmit || !!busy} onClick={async () => {
        if (!pv || parsed === null) return;
        const msg = balanced ? "Setelah selesai, mutasi yang sudah cocok dikunci dan riwayat ini tidak dapat diubah." : `Masih ada selisih ${signed(pv.residual)}. Rekonsiliasi akan disimpan dengan catatan Anda dan tidak dapat diubah.`;
        if (!(await ask({ title: `Selesaikan rekonsiliasi per ${fmtDate(date)}?`, description: msg, confirmLabel: "Selesaikan" }))) return;
        const r = await call("done", "complete_reconciliation", { p_business: businessId, p_cash: cashId, p_date: date, p_statement_balance: parsed, p_notes: notes.trim() || null }, "Rekonsiliasi selesai.");
        if (r.ok) { setBal(""); setNotes(""); }
      }}>{busy === "done" ? "Menyimpan…" : "Selesaikan rekonsiliasi"}</Button>
      {dialog}
    </div>
  );
}
