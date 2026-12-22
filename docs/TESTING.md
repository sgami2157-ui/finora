# Pengujian

## 1. Tes aplikasi (logika murni) — `npm test`
Node test runner (`node --test --experimental-strip-types`, perlu Node >= 22.6). 47 tes: akuntansi (18), CSV (5), F&B (5), app-sync (6), CSV bank (7), periode (6). Tidak menyentuh database.

## 2. Tes SQL (database terisolasi) — `npm run test:db` / `scripts/db-test.sh`
**HANYA untuk Postgres uji terisolasi (lokal/CI/staging).** Skrip menolak `DATABASE_URL` dan host `*supabase*`/`*pooler*`/`*amazonaws*`, dan nama database harus diawali `finora_test`. Tes menulis data sementara lalu di-rollback; sebagian membuat pengguna di `auth.users` (stub) dan karenanya **tidak boleh dijalankan di produksi**.

| Perintah | Fungsi |
|---|---|
| `build` | DB kosong → stub Supabase → semua migrasi → seed (`seed_isolated.sql`) |
| `test` | Menjalankan setiap `supabase/tests/*.sql`; lulus bila ada `ROLLBACK_OK`/`SEMUA TES RLS` dan tidak ada `GAGAL:`/`LOLOS(BUG)`/`DITOLAK(BUG)` |
| `recovery` | Migrasi yang gagal di tengah transaksi tidak meninggalkan perubahan (tanda tangan skema identik) |
| `baseline` | DB kosong sampai migrasi yang diterapkan produksi harus identik dengan `supabase/baseline/production_reference.txt` (9 bagian) |
| `upgrade` | DB skema produksi + aktivitas nyata (`fixture_activity.sql`) → terapkan migrasi baru → data utuh, integritas bersih, tes penjaga lulus |
| `all` | Semua di atas |

Variabel: `PGHOST/PGPORT/PGUSER/PGPASSWORD`, `FINORA_TEST_DB` (default `finora_test`), `FINORA_MIGRATE_UPTO`.

### Audit 11 berkas tes asli (22 Des 2026) dan hasil pada DB terisolasi
| Berkas | Aman di DB terisolasi | Catatan |
|---|---|---|
| bank_reconciliation, cashflow_reconciles, financial_guards, fnb_recipes, ledger_reconciles, owner_equity, stock_integrity, void_invoice | Ya | Mengandalkan satu pemilik+bisnis+rekening kas ("limit 1"); disediakan seed. |
| rls_test | Ya | Membuat 2 pengguna/bisnis sendiri. **Basi**: menguji `select 1 from integrations` yang justru diizinkan (hak kolom aman, 0004). Diperbaiki: kini memeriksa kolom token `encrypted_refresh_token` tidak terbaca (sesuai produksi). |
| period_closing | Ya | **Basi**: memanggil `close_month(date)` (tanda tangan lama). Diperbaiki ke `close_month(bisnis, date)` dan tanggal Jakarta. |
| stub_supabase | — | Bukan tes; stub skema. |
Kedua tes basi sebelumnya menggagalkan pembangunan bersih; klaim "tes lulus" di dokumen lama tidak dapat dipertahankan sampai diperbaiki.

Tes baru Phase 0: `inventory_movement_guard.sql`, `security_grants.sql` (hanya-baca), `role_matrix.sql`, plus `post_upgrade_checks.sql` (hanya-baca, aman di produksi), `fixture_activity.sql`, `seed_isolated.sql`.

## 3. Regresi akuntansi — peta cakupan
| Area | Tes |
|---|---|
| Debit = kredit, validasi jurnal, jurnal posted immutable | `rls_test.sql`, `accounting.test.ts`, `post_upgrade_checks.sql` |
| Posting dan pembalikan jurnal | `rls_test.sql`, `void_invoice.sql` |
| Batalkan faktur (termasuk rantai pembalikan) | `void_invoice.sql`, `inventory_movement_guard.sql` |
| HPP rata-rata tertimbang, pergerakan dan integritas stok | `stock_integrity.sql`, `inventory_movement_guard.sql`, `accounting.test.ts` |
| Penjaga pergerakan stok | `inventory_movement_guard.sql` (+ dibuktikan gagal bila trigger dimatikan) |
| Rekonsiliasi arus kas, buku besar | `cashflow_reconciles.sql`, `ledger_reconciles.sql` |
| Rekonsiliasi bank | `bank_reconciliation.sql`, `bankcsv.test.ts` |
| Penutupan dan penguncian periode | `period_closing.sql` |
| Setoran modal dan prive | `owner_equity.sql` |
| Peran dan hak akses | `role_matrix.sql`, `security_grants.sql`, `financial_guards.sql` |
| Resep F&B | `fnb_recipes.sql`, `fnb.test.ts` |

## 3b. Tes keamanan 0025
`role_matrix.sql` (61 izin per peran), `adversarial_guards.sql` (lintas-tenant, masukan jahat, bendera, TRUNCATE, permintaan opname), `security_grants.sql` (termasuk TRUNCATE). Setiap penjaga dibuktikan dengan mutasi: penjaga dirusak pada salinan DB dan tes harus gagal. Dua pengecualian yang diketahui: hak INSERT `audit_logs` dan trigger penjaga stok pada berkas ini ditutup lapis kedua oleh RLS / diuji di `inventory_movement_guard.sql`.

## 4. CI (`.github/workflows/ci.yml`)
Job `web` (Node 22): gagal bila `package-lock.json` tidak ada, lalu `npm ci` (satu-satunya cara pasang dependensi), `npm test`, `npm run typecheck`, `npm run lint`, `npm run build` (env placeholder non-rahasia). Job `database`: Postgres 16 service, `scripts/db-test.sh all`. **Status: belum pernah dijalankan** (lihat bagian Blocked di laporan Phase 0).

### Lockfile (tindakan manual)
Repo tidak memiliki `package-lock.json` (tidak dapat dibuat di sandbox tanpa jaringan registry; diuji). Jalankan workflow GitHub **Buat lockfile** (Actions → Run workflow), unduh artefak `package-lock`, commit ke repo; atau `npm install --package-lock-only` di komputer berjaringan. Sampai itu dilakukan, job `web` CI GAGAL dengan pesan jelas (disengaja: tidak ada build tanpa lockfile). Jangan memperbarui versi dependensi pada langkah itu.

### Lint
`.eslintrc.json` (`next/core-web-vitals`, `react/no-unescaped-entities` dimatikan karena teks Indonesia memuat tanda kutip) dan devDependencies `eslint ^8.57.1`, `eslint-config-next ^15.0.0` ditambahkan. **Belum dijalankan** (tanpa jaringan di sandbox). Bila `npm run lint` melaporkan temuan pada kode lama, perbaiki bertahap atau turunkan aturan spesifik menjadi `warn`; jangan hapus skrip lint.
