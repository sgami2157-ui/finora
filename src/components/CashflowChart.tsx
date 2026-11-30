"use client";
import { Bar, CartesianGrid, ComposedChart, Line, ResponsiveContainer, Tooltip, XAxis, YAxis, ReferenceLine } from "recharts";
import { compactIDR, fmtDate } from "@/lib/format";
import { formatIDR as idr } from "@/lib/accounting/money";
import type { Gran, PeriodPoint } from "@/lib/data";

const MON = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
function lab(p: string, g: Gran) {
  const [y, m, d] = p.split("-").map(Number);
  if (g === "year") return String(y);
  if (g === "month") return `${MON[m - 1]}${m === 1 ? " " + String(y).slice(2) : ""}`;
  return `${d} ${MON[m - 1]}`;
}

type Row = { period: string; label: string; revenue: number; expense: number; net: number };

function ChartTip({ active, payload }: { active?: boolean; payload?: { payload: Row }[] }) {
  if (!active || !payload?.length) return null;
  const r = payload[0].payload;
  const line = (c: string, n: string, v: number) => (
    <div className="flex items-center justify-between gap-6"><span className="inline-flex items-center gap-2"><i className="size-2 rounded-full" style={{ background: c }} />{n}</span><strong className="tabular-nums">{idr(Math.round(v * 100))}</strong></div>
  );
  return (
    <div className="grid gap-1 rounded-lg border border-line bg-surface px-3 py-2 text-xs text-ink shadow-card">
      <div className="font-semibold text-subtle">{fmtDate(r.period)}</div>
      {line("var(--primary)", "Pendapatan", r.revenue)}
      {line("var(--secondary)", "Pengeluaran", r.expense)}
      {line("var(--success)", "Arus kas bersih", r.net)}
    </div>
  );
}

/** Pendapatan, pengeluaran (batang) dan arus kas bersih (garis), memakai Recharts. Nilai dari server dalam sen. */
export default function CashflowChart({ points, gran }: { points: PeriodPoint[]; gran: Gran }) {
  const rows: Row[] = points.map((p) => ({ period: p.period, label: lab(p.period, gran), revenue: p.revenue / 100, expense: (p.cogs + p.expense) / 100, net: p.cashNet / 100 }));
  const every = Math.max(1, Math.ceil(rows.length / 6));
  const summary = `Arus kas ${rows.length} periode. ` + rows.map((r) => `${r.label}: pendapatan ${compactIDR(r.revenue)}, pengeluaran ${compactIDR(r.expense)}, bersih ${compactIDR(r.net)}`).join("; ");
  const axis = { fontSize: 12, fill: "var(--muted)" };
  return (
    <div>
      <div role="img" aria-label={summary} className="h-[260px] w-full">
        <ResponsiveContainer width="100%" height="100%">
          <ComposedChart data={rows} margin={{ top: 8, right: 8, left: 0, bottom: 0 }} barGap={2}>
            <CartesianGrid vertical={false} stroke="var(--border)" />
            <XAxis dataKey="label" tickLine={false} axisLine={false} tick={axis} interval={every - 1} tickMargin={8} />
            <YAxis tickLine={false} axisLine={false} tick={axis} width={58} tickFormatter={(v: number) => compactIDR(v)} />
            <ReferenceLine y={0} stroke="var(--muted)" strokeOpacity={0.5} />
            <Tooltip content={<ChartTip />} cursor={{ fill: "var(--w05)" }} />
            <Bar dataKey="revenue" name="Pendapatan" fill="var(--primary)" radius={[4, 4, 0, 0]} maxBarSize={22} animationDuration={600} />
            <Bar dataKey="expense" name="Pengeluaran" fill="var(--secondary)" radius={[4, 4, 0, 0]} maxBarSize={22} animationDuration={600} />
            <Line dataKey="net" name="Arus kas bersih" type="monotone" stroke="var(--success)" strokeWidth={2.5} dot={{ r: rows.length > 10 ? 2.5 : 3.5, fill: "var(--success)", strokeWidth: 0 }} activeDot={{ r: 5 }} animationDuration={800} />
          </ComposedChart>
        </ResponsiveContainer>
      </div>
      <div className="legend"><span><i className="dot rev" />Pendapatan</span><span><i className="dot exp" />Pengeluaran (HPP + beban)</span><span><i className="dot net" />Arus kas bersih</span></div>
    </div>
  );
}
