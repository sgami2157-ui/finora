"use client";
import * as React from "react";
import { flexRender, getCoreRowModel, getPaginationRowModel, getSortedRowModel, useReactTable, type ColumnDef, type SortingState } from "@tanstack/react-table";
import { ArrowDown, ArrowUp, ArrowUpDown, ChevronLeft, ChevronRight } from "lucide-react";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

/**
 * `label`: teks untuk tampilan kartu di HP (default: header bila berupa teks).
 * `title`: kolom judul kartu (default: kolom pertama). `action`: kolom aksi, tampil di dasar kartu (default: id "act").
 */
export type RichCol = { id: string; header: React.ReactNode; align?: "right"; sortable?: boolean; className?: string; label?: string; title?: boolean; action?: boolean };
export type RichRow = { id: string; cells: Record<string, React.ReactNode>; sort?: Record<string, string | number> };

/**
 * Tabel TanStack untuk halaman server: sel boleh berupa elemen React (tautan, lencana, tombol aksi).
 * Di layar lebar tampil sebagai tabel; di bawah 640px tampil sebagai kartu agar tidak perlu scroll samping.
 * Pengurutan memakai nilai `sort` per kolom. `lead` = baris pembuka (mis. "Saldo awal"); `foot` = baris total tetap.
 */
export function RichTable({ columns, rows, pageSize = 15, lead, foot }: {
  columns: RichCol[]; rows: RichRow[]; pageSize?: number; lead?: { label: React.ReactNode; value: React.ReactNode };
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

  // Tampilan kartu
  const titleCol = columns.find((c) => c.title) ?? columns[0];
  const isAction = (c: RichCol) => c.action ?? c.id === "act";
  const actionCols = columns.filter((c) => c !== titleCol && isAction(c));
  const fieldCols = columns.filter((c) => c !== titleCol && !isAction(c));
  const label = (c: RichCol) => c.label ?? (typeof c.header === "string" ? c.header : c.id);
  const sortable = columns.filter((c) => c.sortable);
  const sortValue = sorting[0] ? `${sorting[0].id}:${sorting[0].desc ? "desc" : "asc"}` : "";
  const pageRows = table.getRowModel().rows;

  return (
    <div className="grid gap-3">
      {/* Kartu (HP) */}
      <div className="grid gap-3 sm:hidden">
        {sortable.length > 0 && (
          <label className="flex items-center gap-2 text-xs text-subtle">
            Urutkan
            <select value={sortValue} onChange={(e) => { const v = e.target.value; setSorting(v ? [{ id: v.split(":")[0], desc: v.endsWith(":desc") }] : []); }}
              className="h-9 flex-1 rounded-lg border border-line bg-surface px-2 text-sm text-ink">
              <option value="">Bawaan</option>
              {sortable.flatMap((c) => [<option key={c.id + "a"} value={`${c.id}:asc`}>{label(c)} (naik)</option>, <option key={c.id + "d"} value={`${c.id}:desc`}>{label(c)} (turun)</option>])}
            </select>
          </label>
        )}
        {lead && table.getState().pagination.pageIndex === 0 && !sorting.length && (
          <div className="flex items-center justify-between rounded-xl border border-line bg-surface2/60 px-3.5 py-2.5 text-sm italic text-subtle"><span>{lead.label}</span><span className="not-italic tabular-nums">{lead.value}</span></div>
        )}
        <ul className="grid gap-2.5">
          {pageRows.map((r) => (
            <li key={r.id} className="rounded-xl border border-line bg-surface p-3.5 shadow-card">
              <div className="min-w-0 text-sm font-medium">{r.original.cells[titleCol.id]}</div>
              {fieldCols.length > 0 && (
                <dl className="mt-2.5 grid grid-cols-[auto_1fr] items-baseline gap-x-4 gap-y-1.5 text-sm">
                  {fieldCols.map((c) => (
                    <React.Fragment key={c.id}>
                      <dt className="text-xs text-subtle">{label(c)}</dt>
                      <dd className={cn("m-0 min-w-0 text-right tabular-nums", c.align !== "right" && "text-left")}>{r.original.cells[c.id]}</dd>
                    </React.Fragment>
                  ))}
                </dl>
              )}
              {actionCols.some((c) => r.original.cells[c.id]) && <div className="mt-3 flex flex-wrap items-center gap-2 border-t border-line pt-2.5">{actionCols.map((c) => <React.Fragment key={c.id}>{r.original.cells[c.id]}</React.Fragment>)}</div>}
            </li>
          ))}
        </ul>
        {foot && (
          <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1 rounded-xl border-2 border-line bg-surface px-3.5 py-3 text-sm font-semibold">
            {columns.map((c) => foot[c.id] != null && foot[c.id] !== "" ? (
              <React.Fragment key={c.id}><dt>{c === titleCol ? "" : label(c)}</dt><dd className="m-0 text-right tabular-nums">{foot[c.id]}</dd></React.Fragment>
            ) : null)}
          </dl>
        )}
      </div>

      {/* Tabel (layar lebar) */}
      <div className="hidden sm:block">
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
            {pageRows.map((r) => (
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
      </div>

      {pages > 1 && (
        <div className="flex items-center justify-between gap-3 text-sm text-subtle">
          <span aria-live="polite">Halaman {table.getState().pagination.pageIndex + 1} dari {pages} · {rows.length} baris</span>
          <div className="flex gap-2">
            <Button variant="secondary" size="sm" onClick={() => table.previousPage()} disabled={!table.getCanPreviousPage()} aria-label="Halaman sebelumnya"><ChevronLeft /><span className="hidden sm:inline"> Sebelumnya</span></Button>
            <Button variant="secondary" size="sm" onClick={() => table.nextPage()} disabled={!table.getCanNextPage()} aria-label="Halaman berikutnya"><span className="hidden sm:inline">Berikutnya </span><ChevronRight /></Button>
          </div>
        </div>
      )}
    </div>
  );
}
