/** Pemilih periode laporan (murni, tanpa dependensi). Semua tanggal YYYY-MM-DD menurut Asia/Jakarta. */
export type PeriodMode = "day" | "month" | "range";
const ISO = /^\d{4}-\d{2}-\d{2}$/;
const pad = (n: number) => String(n).padStart(2, "0");

export function isIsoDate(s: string | undefined | null): s is string {
  if (!s || !ISO.test(s)) return false;
  const [y, m, d] = s.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
}
export function addDays(iso: string, n: number): string {
  const [y, m, d] = iso.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + n));
  return `${dt.getUTCFullYear()}-${pad(dt.getUTCMonth() + 1)}-${pad(dt.getUTCDate())}`;
}
/** "2026-11" -> {from:"2026-11-01", to:"2026-11-30"} */
export function monthBounds(ym: string): { from: string; to: string } | null {
  const x = ym.match(/^(\d{4})-(\d{2})$/);
  if (!x || +x[2] < 1 || +x[2] > 12) return null;
  const y = +x[1], m = +x[2];
  return { from: `${y}-${pad(m)}-01`, to: `${y}-${pad(m)}-${pad(new Date(Date.UTC(y, m, 0)).getUTCDate())}` };
}
export function monthOf(iso: string): string { return iso.slice(0, 7); }

/** Rentang dari parameter URL: tanggal tidak valid → bawaan; terbalik → ditukar. */
export function resolveRange(from: string | undefined, to: string | undefined, def: { from: string; to: string }): { from: string; to: string } {
  let f = isIsoDate(from) ? from : null, t = isIsoDate(to) ? to : null;
  if (f && !t) t = f === def.from ? def.to : f; // hanya "dari": satu hari
  if (!f && t) f = t;
  if (!f || !t) return def;
  return f <= t ? { from: f, to: t } : { from: t, to: f };
}
export function detectMode(from: string, to: string): PeriodMode {
  if (from === to) return "day";
  const mb = monthBounds(monthOf(from));
  return mb && mb.from === from && mb.to === to ? "month" : "range";
}
export type Preset = { key: string; label: string; from: string; to: string };
export function presets(today: string): Preset[] {
  const thisM = monthBounds(monthOf(today))!;
  const prevM = monthBounds(monthOf(addDays(thisM.from, -1)))!;
  const y = today.slice(0, 4);
  return [
    { key: "today", label: "Hari ini", from: today, to: today },
    { key: "yesterday", label: "Kemarin", from: addDays(today, -1), to: addDays(today, -1) },
    { key: "month", label: "Bulan ini", ...thisM },
    { key: "prevmonth", label: "Bulan lalu", ...prevM },
    { key: "year", label: "Tahun ini", from: `${y}-01-01`, to: `${y}-12-31` },
  ];
}
const MONTHS = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
const SHORT = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
const dm = (iso: string) => { const [y, m, d] = iso.split("-").map(Number); return `${d} ${SHORT[m - 1]} ${y}`; };
/** Label ramah: "Senin, 6 Des 2026" / "Desember 2026" / "1 Des – 6 Des 2026". */
export function periodLabel(from: string, to: string): string {
  const mode = detectMode(from, to);
  if (mode === "day") return dm(from);
  if (mode === "month") return `${MONTHS[+from.slice(5, 7) - 1]} ${from.slice(0, 4)}`;
  return `${dm(from)} – ${dm(to)}`;
}
