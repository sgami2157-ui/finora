-- 0022 (NO-OP sejak Phase 0, 22 Des 2026).
-- Dulu berisi koreksi data produksi (membalik 2 jurnal aktif sisa INV-202612-025A8C untuk satu UUID bisnis tertentu) dan GAGAL pada
-- database kosong karena assert jumlah baris. Koreksi itu SUDAH diterapkan ke produksi pada 13 Des 2026. Isi asli diarsipkan di
-- supabase/data-fixes/2026-12-13_0022_fix_void_025a8c_residual.sql. Nomor versi dipertahankan (produksi: 20261213042416).
select 1;
