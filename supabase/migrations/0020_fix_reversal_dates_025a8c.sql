-- 0020 (NO-OP sejak Phase 0, 22 Des 2026).
-- Berkas ini dulu berisi koreksi data satu kali untuk bisnis produksi tertentu (mengubah tanggal 4 jurnal pembalik INV-202612-025A8C dengan
-- mematikan trigger penjaga sementara). Koreksi itu SUDAH diterapkan ke produksi pada 13 Des 2026 dan tidak boleh berjalan otomatis di
-- database lain. Isi aslinya diarsipkan apa adanya di supabase/data-fixes/2026-12-13_0020_fix_reversal_dates_025a8c.sql.
-- Nomor versi dipertahankan agar riwayat migrasi produksi (20261213040722) tetap cocok dengan berkas ini. Lihat docs/DATABASE.md.
select 1;
