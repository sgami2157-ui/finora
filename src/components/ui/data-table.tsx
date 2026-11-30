"use client";
import * as React from "react";
import { flexRender, getCoreRowModel, getPaginationRowModel, getSortedRowModel, useReactTable, type ColumnDef, type SortingState } from "@tanstack/react-table";
import { ArrowDown, ArrowUp, ArrowUpDown, ChevronLeft, ChevronRight } from "lucide-react";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

/** Tabel data (TanStack Table): urut per kolom, halaman, dan keyboard-friendly. Kolom dapat memberi meta.className. */
export function DataTable<TData, TValue>({ columns, data, pageSize = 15, empty }: { columns: ColumnDef<TData, TValue>[]; data: TData[]; pageSize?: number; empty?: React.ReactNode }) {
  const [sorting, setSorting] = React.useState<SortingState>([]);
  const table = useReactTable({
    data, columns, state: { sorting }, onSortingChange: setSorting,
    getCoreRowModel: getCoreRowModel(), getSortedRowModel: getSortedRowModel(), getPaginationRowModel: getPaginationRowModel(),
    initialState: { pagination: { pageSize } },
  });
  const rows = table.getRowModel().rows;
  const pages = table.getPageCount();
  return (
    <div className="grid gap-3">
      <Table>
        <TableHeader>
          {table.getHeaderGroups().map((hg) => (
            <TableRow key={hg.id} className="hover:bg-transparent">
              {hg.headers.map((h) => {
                const cls = (h.column.columnDef.meta as { className?: string } | undefined)?.className;
                const dir = h.column.getIsSorted();
                return (
                  <TableHead key={h.id} className={cls} aria-sort={dir === "asc" ? "ascending" : dir === "desc" ? "descending" : "none"}>
                    {h.isPlaceholder ? null : h.column.getCanSort() ? (
                      <button type="button" onClick={h.column.getToggleSortingHandler()}
                        className={cn("inline-flex items-center gap-1 rounded border-0 bg-transparent p-0 text-xs font-semibold uppercase tracking-wide text-subtle hover:text-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary/40", cls?.includes("text-right") && "flex-row-reverse")}>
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
          {rows.length ? rows.map((r) => (
            <TableRow key={r.id}>
              {r.getVisibleCells().map((c) => <TableCell key={c.id} className={(c.column.columnDef.meta as { className?: string } | undefined)?.className}>{flexRender(c.column.columnDef.cell, c.getContext())}</TableCell>)}
            </TableRow>
          )) : <TableRow className="hover:bg-transparent"><TableCell colSpan={columns.length} className="py-10 text-center text-subtle">{empty ?? "Tidak ada data."}</TableCell></TableRow>}
        </TableBody>
      </Table>
      {pages > 1 && (
        <div className="flex items-center justify-between gap-3 text-sm text-subtle">
          <span aria-live="polite">Halaman {table.getState().pagination.pageIndex + 1} dari {pages} · {data.length} baris</span>
          <div className="flex gap-2">
            <Button variant="secondary" size="sm" onClick={() => table.previousPage()} disabled={!table.getCanPreviousPage()} aria-label="Halaman sebelumnya"><ChevronLeft /> Sebelumnya</Button>
            <Button variant="secondary" size="sm" onClick={() => table.nextPage()} disabled={!table.getCanNextPage()} aria-label="Halaman berikutnya">Berikutnya <ChevronRight /></Button>
          </div>
        </div>
      )}
    </div>
  );
}
