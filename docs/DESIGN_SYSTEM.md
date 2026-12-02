# Sistem desain FINORA (v3.x)

## Prinsip
Kegunaan di atas dekorasi. Datar, bayangan minimal, tanpa glassmorphism, gradien hanya untuk kilau skeleton. Terang sebagai bawaan, gelap opsional. Semua warna berasal dari token; tidak ada warna tetap di komponen.

## Token (`src/app/globals.css`)
- Terang: `:root, html[data-theme="light"]`. Gelap: `html[data-theme="dark"]`. Pilihan disimpan di `localStorage["finora:theme"]`, skrip awal di `layout.tsx` mencegah kedipan.
- Warna: `--bg --card --card-2 --sidebar --text --muted --border --primary --primary-fg --success --danger --warn`, plus tripel `--primary-rgb --success-rgb --danger-rgb --warn-rgb` untuk transparansi (`rgb(var(--primary-rgb) / .12)`).
- Bentuk: `--radius` (12px, kontrol) dan `--radius-lg` (16px, kartu/panel). Bayangan: `--shadow`. Font: Inter (`--font-sans`).
- Tailwind memetakan token yang sama (`tailwind.config.mjs`): `bg-surface`, `text-ink`, `text-subtle`, `border-line`, `bg-primary`, `text-success`, dst.

## Komponen
- `src/components/ui/*` — gaya shadcn/ui: Button, Card, Badge, Input/Label, Table, Dialog, DropdownMenu, Tooltip, Skeleton, Separator, RichTable, ConfirmDialog (`useConfirm`).
- `RichTable` (TanStack Table): untuk halaman server. Sel boleh elemen React; urut memakai nilai `sort`. Di bawah 640px tampil sebagai kartu (kolom `title`, `label`, `action` mengatur susunannya) dengan pilihan Urutkan.
- Semua gaya `:hover` di `globals.css` dibungkus `@media (hover: hover)` agar tidak menempel di layar sentuh. Aturan hover baru harus mengikuti pola yang sama.
- `src/components/v2/*` — PageTransition (opacity saja), PageSkeleton, TransactionsTable.
- `src/components/ui.tsx` (berkas lama): PageHead, Kpi, Panel, Empty, Badge, LinkButton, Callout — gaya CSS lama yang sudah memakai token. API dipertahankan agar semua halaman konsisten.
- Grafik: Recharts (`CashflowChart`), warna dari token.
- Status halaman: `app/(app)/loading.tsx` (skeleton), `error.tsx` (coba lagi), `template.tsx` (transisi).

## Tailwind: mode utilitas saja (keputusan tetap)
Tailwind dipakai tanpa preflight (`corePlugins: { preflight: false }`). CSS dasar FINORA di `globals.css` adalah lapisan dasar; setiap komponen `ui/*` menetralkan sendiri gaya elemen global yang tidak diinginkan (`border-0 p-0 bg-transparent` pada tombol). Alasan: preflight mengubah heading, daftar, paragraf, dan SVG inline di seluruh halaman, dan itu tidak dapat diuji tanpa regresi visual penuh.
`content` hanya memindai berkas yang memakai kelas Tailwind (pemindai membuat utilitas dari kata apa pun, mis. `filter`, `table`, `grid`, sehingga dapat bentrok dengan kelas CSS lama).
Untuk memakai kelas Tailwind di berkas baru: tambahkan berkasnya ke `content` di `tailwind.config.mjs`.

## Status migrasi
Memakai komponen shadcn/TanStack: Transaksi, Penjualan, Pembelian, Biaya, Jurnal, Pelanggan & Pemasok, Produk, Buku Besar, Kas, Neraca Saldo (laporan), semua dialog konfirmasi (`useConfirm`), grafik arus kas (Recharts), layar loading/error.
Memakai kelas CSS lama yang sudah mengikuti token: Dashboard, Landing, Auth, formulir, tabel ringkas Laporan/Analisis, kartu dan panel (`ui.tsx`).

## Pemeriksaan sebelum rilis
`npm test`; `tsc --noEmit`; build Vercel; periksa kedua tema dan lebar 390px.
