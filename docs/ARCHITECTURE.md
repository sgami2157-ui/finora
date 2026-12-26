# Arsitektur FINORA (keadaan sebenarnya, per Phase 0 / 22 Des 2026)

## Lapisan
- **Web:** Next.js 15.5 App Router, React 19, TypeScript strict. Halaman server membaca lewat klien Supabase ber-cookie (peran `authenticated`, tunduk RLS). Komponen klien memanggil RPC. 22 halaman terautentikasi, rute API untuk Google Drive, push, cron, ekspor, pencarian, versi.
- **Gaya:** Tailwind v3 (utilitas saja, preflight mati) + komponen gaya shadcn + CSS kustom lama di `src/app/globals.css` (belum seluruhnya dimigrasi). `tailwind.config.mjs` harus mendaftarkan setiap berkas yang memakai kelas Tailwind.
- **Backend:** Supabase Postgres (ap-southeast-1) dengan RLS, RPC plpgsql, dan trigger penjaga. Vercel menjalankan fungsi di `iad1`.
- **Mesin akuntansi TypeScript** (`src/lib/accounting`): validasi jurnal, laporan, HPP rata-rata, dipakai halaman dan diuji (`tests/`). Logika yang sama ada di plpgsql; belum ada tes silang otomatis (utang teknis).

## Aturan integritas yang benar-benar ditegakkan di database
- Jurnal: `draft → posted → reversed`. Trigger menolak posting bila debit ≠ kredit, kurang dari 2 baris, total nol, atau periode terkunci (`business_settings.locked_until`); jurnal non-draft tidak dapat diubah/dihapus (kecuali transisi posted→reversed oleh pembalikan).
- Pola **bendera transaksi lokal** (`set_config(..., true)`) untuk jalur tulis resmi: `finora.fin_write` (faktur, pembayaran), `finora.stock_write` (stok produk dan **pergerakan stok** sejak 0023), `finora.bank_write` (rekonsiliasi bank), `finora.void_write` (pembalikan jurnal terhubung). Penulisan langsung dari klien tanpa bendera ditolak oleh trigger. Bendera bertahan sampai akhir transaksi, jadi tes mereset sebelum menguji penjaga.
- RLS tanpa kebijakan UPDATE/DELETE membuat pernyataan **diam-diam mempengaruhi 0 baris** (bukan error); tes harus memeriksa baris, bukan hanya galat.
- Tanggal "hari ini" memakai `jakarta_today()`, bukan `current_date` (UTC).
- Uang: `numeric(18,2)` di DB, sen bilangan bulat di aplikasi.
- Persediaan: `products.stock_qty/stock_value` dan `inventory_movements` hanya berubah lewat `stock_in`, `create_sale`, `adjust_stock`, `void_invoice`. HPP rata-rata tertimbang: nilai keluar = `qty × stock_value / stock_qty`, kuantitas terakhir menghabiskan sisa nilai.
- Faktur: `invoices` + `payments`; piutang/utang = faktur belum lunas. Batalkan faktur (`void_invoice`) membalik semua jurnal aktif (mengikuti rantai pembalikan), mengembalikan stok, menandai faktur.

## Bagian yang BELUM ada (jangan diasumsikan)
Stok bahan baku (tabel `ingredients` hanya nama/satuan/harga acuan), deduksi stok dari resep, HPP dari resep, waste, konsumsi karyawan, kasbon, rekonsiliasi laci kas, opname terstruktur, retur, pajak, FIFO, UI manajemen peran, tes e2e.

## Migrasi dan pengujian
Lihat `docs/DATABASE.md` dan `docs/TESTING.md`. Keamanan: `docs/SECURITY.md`.

## Integrasi
Google Drive (OAuth server-side, `drive.file`, belum diverifikasi dengan akun nyata), web push + cron harian, 2FA TOTP opsional, PWA dan pembungkus Capacitor Android. AI dinonaktifkan; Macaly tidak terverifikasi.
