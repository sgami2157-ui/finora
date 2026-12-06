"use client";
import { useMemo, useState } from "react";
import { addDays, detectMode, monthBounds, monthOf, presets, type PeriodMode } from "@/lib/period";
import { todayJakarta } from "@/lib/format";

/** Pemilih periode laporan: Harian / Bulanan / Rentang + tombol cepat. Mengirim ?from=&to= lewat GET (tanpa JavaScript tambahan di server). */
export function PeriodFilter({ from, to, action = "/reports" }: { from: string; to: string; action?: string }) {
  const today = todayJakarta();
  const [mode, setMode] = useState<PeriodMode>(detectMode(from, to));
  const [day, setDay] = useState(from === to ? from : to);
  const [month, setMonth] = useState(monthOf(from));
  const [f, setF] = useState(from);
  const [t, setT] = useState(to);
  const quick = useMemo(() => presets(today), [today]);

  const mb = monthBounds(month);
  const eff = mode === "day" ? { from: day, to: day } : mode === "month" ? (mb ?? { from, to }) : { from: f, to: t };
  const ok = !!eff.from && !!eff.to;
  const MODES: [PeriodMode, string][] = [["day", "Harian"], ["month", "Bulanan"], ["range", "Rentang"]];
  return (
    <div className="period">
      <div className="period-quick" role="group" aria-label="Pilihan cepat">
        {quick.map((p) => {
          const on = p.from === from && p.to === to;
          return <a key={p.key} href={`${action}?from=${p.from}&to=${p.to}`} className={on ? "chip on" : "chip"} aria-current={on ? "true" : undefined}>{p.label}</a>;
        })}
      </div>
      <form className="filter" method="get" action={action}>
        <div className="seg" role="radiogroup" aria-label="Jenis periode">
          {MODES.map(([k, l]) => <button key={k} type="button" role="radio" aria-checked={mode === k} className={mode === k ? "on" : ""} onClick={() => setMode(k)}>{l}</button>)}
        </div>
        {mode === "day" && (
          <label className="field"><span>Tanggal</span>
            <div className="period-step">
              <button type="button" className="icon-btn" aria-label="Hari sebelumnya" onClick={() => setDay(addDays(day, -1))}>‹</button>
              <input type="date" value={day} max={today} onChange={(e) => e.target.value && setDay(e.target.value)} required />
              <button type="button" className="icon-btn" aria-label="Hari berikutnya" disabled={day >= today} onClick={() => setDay(addDays(day, 1))}>›</button>
            </div>
          </label>
        )}
        {mode === "month" && (
          <label className="field"><span>Bulan</span><input type="month" value={month} max={monthOf(today)} onChange={(e) => e.target.value && setMonth(e.target.value)} required /></label>
        )}
        {mode === "range" && (
          <>
            <label className="field"><span>Dari</span><input type="date" value={f} onChange={(e) => setF(e.target.value)} required /></label>
            <label className="field"><span>Sampai</span><input type="date" value={t} min={f || undefined} onChange={(e) => setT(e.target.value)} required /></label>
          </>
        )}
        <input type="hidden" name="from" value={eff.from} />
        <input type="hidden" name="to" value={eff.to} />
        <button className="primary" disabled={!ok}>Tampilkan</button>
      </form>
    </div>
  );
}
