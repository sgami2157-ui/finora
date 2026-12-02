"use client";
import Link from "next/link";
import { RichTable, type RichCol } from "@/components/ui/rich-table";
import { Badge, type BadgeProps } from "@/components/ui/badge";

export type TxRow = {
  key: string; date: string; dateLabel: string; kind: string; kindLabel: string; variant: NonNullable<BadgeProps["variant"]>;
  ref: string; inv: string; note: string; amount: number; amountLabel: string; sign: "+" | "−" | "";
};

const columns: RichCol[] = [
  { id: "date", header: "Tanggal", sortable: true },
  { id: "kind", header: "Jenis" },
  { id: "ref", header: "Referensi", title: true },
  { id: "amount", header: "Jumlah", align: "right", sortable: true },
];

export default function TransactionsTable({ rows }: { rows: TxRow[] }) {
  return (
    <RichTable
      columns={columns}
      rows={rows.map((t) => ({
        id: t.key,
        cells: {
          date: <span className="whitespace-nowrap">{t.dateLabel}</span>,
          kind: <Badge variant={t.variant}>{t.kindLabel}</Badge>,
          ref: (
            <div className="grid gap-0.5">
              {t.ref !== "–" ? <Link href={`/invoices/${t.inv}`} className="font-mono text-primary hover:underline">{t.ref}</Link> : <span className="font-mono">{t.ref}</span>}
              {t.note && <small className="max-w-[28ch] truncate text-xs text-subtle">{t.note}</small>}
            </div>
          ),
          amount: <span className="whitespace-nowrap font-medium">{t.sign && `${t.sign} `}{t.amountLabel}</span>,
        },
        sort: { date: t.date, amount: t.amount },
      }))}
    />
  );
}
