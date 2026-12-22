-- 0024: pengerasan hak akses (temuan audit & tinjauan keamanan Phase 0). Belum diterapkan ke produksi; perlu persetujuan pemilik.
-- Semua perubahan hanya MENCABUT hak yang tidak dipakai aplikasi; tidak mengubah data, tidak mengubah RLS, tidak mengubah logika RPC.
--
-- 1) period_closings_immutable (fungsi trigger) masih dapat dieksekusi anon. Aman dicabut: Postgres memeriksa EXECUTE saat CREATE TRIGGER,
--    bukan saat trigger berjalan (diuji: supabase/tests/security_grants.sql dan period_closing.sql).
revoke all on function period_closings_immutable() from public, anon;
-- 2) anon memiliki hak SELECT/INSERT/UPDATE/DELETE pada seluruh tabel public (default Supabase). Saat ini hanya RLS yang menahannya
--    (tidak ada kebijakan untuk anon). Aplikasi tidak mengakses tabel tanpa login (halaman publik hanya memanggil Auth), jadi hak ini dicabut
--    sebagai pertahanan berlapis, termasuk untuk tabel yang dibuat di masa depan.
revoke all on all tables in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
-- 3) audit_logs hanya ditulis oleh trigger write_audit (SECURITY DEFINER, tidak terpengaruh) dan dibaca klien. Hak tulis authenticated dicabut
--    agar log audit append-only juga pada tingkat hak akses, bukan hanya karena tidak ada kebijakan RLS.
revoke insert, update, delete on audit_logs from authenticated;
-- 4) TRUNCATE melewati RLS dan seluruh trigger baris (termasuk penjaga jurnal/stok). Produksi (dibaca 2026-12-22): authenticated dan anon memiliki
--    TRUNCATE pada 25 dari 26 tabel. PostgREST tidak mengekspos TRUNCATE, jadi tidak terjangkau lewat API, tetapi hak ini tidak dipakai aplikasi.
--    TRIGGER dan REFERENCES juga tidak diperlukan peran klien. service_role/postgres tidak terpengaruh.
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, references, trigger on tables from anon, authenticated;
