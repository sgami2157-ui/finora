# Verifikasi staging dan klon produksi (Phase 0 Final Review, Task 3 dan 5)

**Status saat ini: BLOCKED.** Belum ada project staging Supabase dan belum ada backup produksi yang dapat dipulihkan dari lingkungan kerja ini.
Tes pada DB lokal sintetis (`scripts/db-test.sh all`) adalah bukti logika migrasi, **bukan** bukti kompatibilitas produksi dan **bukan** verifikasi staging.

## A. Klon produksi dari backup (Task 3)
1. Supabase → Database → Backups: unduh backup harian (atau PITR ke project baru). Jangan menjalankan apa pun terhadap produksi.
2. Pulihkan ke Postgres 16 LOKAL (bukan layanan terkelola): `createdb finora_restore_YYYYMMDD` lalu `psql -d finora_restore_YYYYMMDD -f backup.sql`. Skema `auth`/`extensions` mungkin perlu dipulihkan juga agar `auth.users` dan fungsi `auth.uid()` tersedia.
3. `FINORA_RESTORE_DB=finora_restore_YYYYMMDD bash scripts/clone-compat.sh run`
   - menolak `DATABASE_URL`, host Supabase/pooler/AWS, dan nama DB selain `finora_restore*`;
   - mengambil snapshot sebelum (jumlah baris + hash jurnal, baris jurnal, faktur termasuk yang di-void, stok, pergerakan, audit log, anggota/peran, `locked_until`, penutupan periode, total debit/kredit) dan pemeriksaan integritas;
   - menerapkan 0023, 0024, 0025 (satu transaksi per berkas), mengambil snapshot sesudah, lalu diff. Hasil tulis ke `docs/reports/clone-compat-<db>.md`.
   - Lulus bila diff kosong dan semua pemeriksaan integritas 0/false. Data historis tidak pernah diubah oleh migrasi.
4. Jalankan juga `supabase/tests/security_grants.sql` pada klon, lalu `baseline` (ringkasan skema klon vs `supabase/baseline/production_reference.txt`).

## B. Staging (Task 5)
1. Buat project Supabase baru "finora-staging" (bukan produksi). Terapkan 0001..0025 dengan `supabase db push` (aman: riwayat kosong).
2. Dashboard staging: Auth → URL, Leaked Password Protection, buat 4 pengguna uji (owner, admin, accountant, staff) dan tambahkan ke satu bisnis uji lewat owner. Tautkan satu Vercel Preview ke env staging (bukan env produksi).
3. Daftar uji per peran (centang hasilnya di PR):
   - **Semua peran:** login, halaman dashboard terbuka, data hanya bisnis sendiri.
   - **Owner:** stok masuk, penjualan tunai dan kredit, pembayaran piutang, jurnal manual + pembalikan, void faktur, tutup bulan, **buka kembali periode** (alasan wajib; ada baris `reopen` di riwayat penutupan), upaya `update business_settings set locked_until` lewat API harus ditolak.
   - **Admin:** sama seperti owner kecuali buka kembali periode (harus ditolak) dan ubah anggota (ditolak).
   - **Accountant:** jurnal manual, pembalikan, void faktur, setujui permintaan opname, ubah nama akun; tutup bulan harus ditolak.
   - **Staff:** stok masuk, penjualan (jurnal otomatis tercipta), pembayaran, kirim permintaan opname (stok tidak berubah); jurnal manual, ubah akun, tambah rekening, adjust_stock langsung, setujui permintaan: semua ditolak dengan pesan jelas.
   - **Rekonsiliasi:** neraca saldo seimbang, laba rugi cocok dengan jurnal, `post_upgrade_checks.sql` semua 0/false.
4. Hasil dicatat di PR; tidak ada deploy produksi sebelum persetujuan eksplisit.
