"use client";
import Link from "next/link";
import type { ColumnDef } from "@tanstack/react-table";
import { DataTable } from "@/components/ui/data-table";
import { Badge, type BadgeProps } from "@/components/ui/badge";

export type TxRow = {
  key: string; date: string; dateLabel: string; kind: string; kindLabel: string; variant: NonNullable<BadgeProps["variant"]>;
  ref: string; inv: string; note: string; amount: number; amountLabel: string; sign: "+" | "−" | "";
};

const columns: ColumnDef<TxRow>[] = [
  { accessorKey: "date", header: "Tanggal", cell: ({ row }) => <span className="whitespace-nowrap">{row.original.dateLabel}</span> },
  { accessorKey: "kind", header: "Jenis", cell: ({ row }) => <Badge variant={row.original.variant}>{row.original.kindLabel}</Badge> },
  {
    accessorKey: "ref", header: "Referensi",
    cell: ({ row }) => {
      const t = row.original;
      return (
        <div className="grid gap-0.5">
          {t.ref !== "–" ? <Link href={`/invoices/${t.inv}`} className="font-mono text-primary hover:underline">{t.ref}</Link> : <span className="font-mono">{t.ref}</span>}
          {t.note && <small className="max-w-[28ch] truncate text-xs text-subtle">{t.note}</small>}
        </div>
      );
    },
  },
  {
    accessorKey: "amount", header: "Jumlah", meta: { className: "text-right tabular-nums" },
    cell: ({ row }) => <span className="whitespace-nowrap font-medium">{row.original.sign && `${row.original.sign} `}{row.original.amountLabel}</span>,
  },
];

export default function TransactionsTable({ rows }: { rows: TxRow[] }) {
  return <DataTable columns={columns} data={rows} pageSize={15} />;
}
