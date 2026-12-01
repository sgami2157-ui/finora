"use client";
import * as React from "react";
import { flexRender, getCoreRowModel, getPaginationRowModel, getSortedRowModel, useReactTable, type ColumnDef, type SortingState } from "@tanstack/react-table";
import { ArrowDown, ArrowUp, ArrowUpDown, ChevronLeft, ChevronRight } from "lucide-react";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

export type RichCol = { id: string; header: React.ReactNode; align?: "right"; sortable?: boolean; className?: string };
export type RichRow = { id: string; cells: Record<string, React.ReactNode>; sort?: Record<string, string | number> };

/**
 * Tabel TanStack untuk halaman server: sel boleh berupa elemen React (tautan, lencana, tombol aksi).
 * Pengurutan memakai nilai `sort` per kolom. `lead` = baris pembuka (mis. "Saldo awal" pada buku besar).
 */
export function RichTable({ columns, rows, pageSize = 15, lead, foot }: {
  columns: RichCol[]; rows: RichRow[]; pageSize?: number; lead?: { label: React.ReactNode; value: React.ReactNode };
  /** Baris total yang selalu tampil di bawah, di luar pembagian halaman. */
  foot?: Record<string, React.ReactNode>;
}) {
  const [sorting, setSorting] = React.useState<SortingState>([]);
  const defs = React.useMemo<ColumnDef<RichRow>[]>(() => columns.map((c) => ({
    id: c.id,
    header: () => c.header,
    accessorFn: (r) => r.sort?.[c.id] ?? "",
    cell: ({ row }) => row.original.cells[c.id],
    enableSorting: !!c.sortable,
    meta: { className: cn(c.align === "right" && "text-right tabular-nums", c.className) },
  })), [columns]);
  const table = useReactTable({
    data: rows, columns: defs, state: { sorting }, onSortingChange: setSorting, getRowId: (r) => r.id,
    getCoreRowModel: getCoreRowModel(), getSortedRowModel: getSortedRowModel(), getPaginationRowModel: getPaginationRowModel(),
    initialState: { pagination: { pageSize } },
  });
  const pages = table.getPageCount();
  const cls = (c: { columnDef: { meta?: unknown } }) => (c.columnDef.meta as { className?: string } | undefined)?.className;
  return (
    <div className="grid gap-3">
      <Table>
        <TableHeader>
          {table.getHeaderGroups().map((hg) => (
            <TableRow key={hg.id} className="hover:bg-transparent">
              {hg.headers.map((h) => {
                const dir = h.column.getIsSorted();
                const right = cls(h.column)?.includes("text-right");
                return (
                  <TableHead key={h.id} className={cls(h.column)} aria-sort={dir === "asc" ? "ascending" : dir === "desc" ? "descending" : undefined}>
                    {h.column.getCanSort() ? (
                      <button type="button" onClick={h.column.getToggleSortingHandler()}
                        className={cn("inline-flex items-center gap-1 rounded border-0 bg-transparent p-0 text-xs font-semibold uppercase tracking-wide text-subtle hover:text-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary/40", right && "flex-row-reverse")}>
                        {flexRender(h.column.columnDef.header, h.getContext())}
                        {dir === "asc" ? <ArrowUp className="size-3" aria-hidden /> : dir === "desc" ? <ArrowDown className="size-3" aria-hidden /> : <ArrowUpDown className="size-3 opacity-50" aria-hidden />}
                      </button>
                    ) : flexRender(h.column.columnDef.header, h.getContext())}
                  </TableHead>
                );
              })}
            </TableRow>
          ))}
        </TableHeader>
        <TableBody>
          {lead && table.getState().pagination.pageIndex === 0 && !sorting.length && (
            <TableRow className="bg-surface2/50 italic text-subtle hover:bg-surface2/50">
              <TableCell colSpan={columns.length - 1}>{lead.label}</TableCell>
              <TableCell className="text-right tabular-nums not-italic">{lead.value}</TableCell>
            </TableRow>
          )}
          {table.getRowModel().rows.map((r) => (
            <TableRow key={r.id}>{r.getVisibleCells().map((c) => <TableCell key={c.id} className={cls(c.column)}>{flexRender(c.column.columnDef.cell, c.getContext())}</TableCell>)}</TableRow>
          ))}
        </TableBody>
        {foot && (
          <tfoot>
            <tr className="border-t-2 border-line font-semibold">
              {columns.map((c) => <TableCell key={c.id} className={cn(c.align === "right" && "text-right tabular-nums", c.className)}>{foot[c.id]}</TableCell>)}
            </tr>
          </tfoot>
        )}
      </Table>
      {pages > 1 && (
        <div className="flex items-center justify-between gap-3 text-sm text-subtle">
          <span aria-live="polite">Halaman {table.getState().pagination.pageIndex + 1} dari {pages} · {rows.length} baris</span>
          <div className="flex gap-2">
            <Button variant="secondary" size="sm" onClick={() => table.previousPage()} disabled={!table.getCanPreviousPage()} aria-label="Halaman sebelumnya"><ChevronLeft /> Sebelumnya</Button>
            <Button variant="secondary" size="sm" onClick={() => table.nextPage()} disabled={!table.getCanNextPage()} aria-label="Halaman berikutnya">Berikutnya <ChevronRight /></Button>
          </div>
        </div>
      )}
    </div>
  );
}
