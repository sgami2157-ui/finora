# Sistem desain FINORA (v3.x)

## Prinsip
Kegunaan di atas dekorasi. Datar, bayangan minimal, tanpa glassmorphism, gradien hanya untuk kilau skeleton. Terang sebagai bawaan, gelap opsional. Semua warna berasal dari token; tidak ada warna tetap di komponen.

## Token (`src/app/globals.css`)
- Terang: `:root, html[data-theme="light"]`. Gelap: `html[data-theme="dark"]`. Pilihan disimpan di `localStorage["finora:theme"]`, skrip awal di `layout.tsx` mencegah kedipan.
- Warna: `--bg --card --card-2 --sidebar --text --muted --border --primary --primary-fg --success --danger --warn`, plus tripel `--primary-rgb --success-rgb --danger-rgb --warn-rgb` untuk transparansi (`rgb(var(--primary-rgb) / .12)`).
- Bentuk: `--radius` (12px, kontrol) dan `--radius-lg` (16px, kartu/panel). Bayangan: `--shadow`. Font: Inter (`--font-sans`).
- Tailwind memetakan token yang sama (`tailwind.config.mjs`): `bg-surface`, `text-ink`, `text-subtle`, `border-line`, `bg-primary`, `text-success`, dst.

## Komponen
- `src/components/ui/*` — gaya shadcn/ui: Button, Card, Badge, Input/Label, Table, Dialog, DropdownMenu, Tooltip, Skeleton, Separator, DataTable, RichTable.
- `RichTable` (TanStack Table): untuk halaman server. Sel boleh elemen React; urut memakai nilai `sort`. `DataTable`: untuk data murni.
- `src/components/v2/*` — PageTransition (opacity saja), PageSkeleton, TransactionsTable.
- `src/components/ui.tsx` (berkas lama): PageHead, Kpi, Panel, Empty, Badge, LinkButton, Callout — gaya CSS lama yang sudah memakai token. API dipertahankan agar semua halaman konsisten.
- Grafik: Recharts (`CashflowChart`), warna dari token.
- Status halaman: `app/(app)/loading.tsx` (skeleton), `error.tsx` (coba lagi), `template.tsx` (transisi).

## Tailwind: aturan migrasi
Preflight (reset gaya) DIMATIKAN dan `content` hanya memindai berkas yang sudah memakai kelas Tailwind. Alasan: pemindai membuat utilitas dari kata apa pun di berkas (mis. `filter`, `table`, `grid`) dan dapat bentrok dengan kelas CSS lama.
Untuk memigrasi sebuah halaman: (1) tulis ulang dengan komponen `ui/*`, (2) tambahkan berkasnya ke `content` di `tailwind.config.mjs`, (3) hapus aturan CSS lama yang tidak terpakai. Setelah semua halaman pindah: aktifkan preflight dan hapus CSS lama.

## Yang belum dimigrasi
Halaman Laporan, Analisis, formulir (InvoiceForm, JournalForm, dll.), Dashboard, Landing, dan Auth masih memakai kelas CSS lama (sudah mengikuti token terang/gelap).

## Pemeriksaan sebelum rilis
`npm test`; `tsc --noEmit`; build Vercel; periksa kedua tema dan lebar 390px.
