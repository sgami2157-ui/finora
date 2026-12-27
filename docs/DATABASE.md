# Database dan migrasi

Sumber kebenaran skema: berkas di `supabase/migrations/` (diterapkan berurutan menurut nomor). Produksi: project Supabase `ukhbdpuhotrvcllgqlbn` (ap-southeast-1). Produksi memakai catatan migrasi Supabase; per 22 Des 2026 migrasi yang diterapkan sampai **0022**.

## Daftar migrasi dan dependensi
| # | Isi | Bergantung pada |
|---|---|---|
| 0001 | Skema inti, enum, tabel | — |
| 0002 | Fungsi dan trigger jurnal (posting, penjaga, pembalikan) | 0001 |
| 0003 | RLS dan kebijakan per peran | 0001–0002 |
| 0004 | Hardening (view integrations, hak kolom) | 0003 |
| 0005 | create_cash_account, create_invoice, monthly_summary | 0002 |
| 0006 | Persediaan: guard_stock_write, create_product, stock_in, create_sale, adjust_stock | 0005 |
| 0007–0009 | period_summary, min_stock, cashflow_report | 0005–0006 |
| 0010 | Penjaga faktur/pembayaran (finora.fin_write) | 0005 |
| 0011–0012 | Optimasi RLS/indeks, ledger_report | 0003 |
| 0013 | push_subscriptions, backup_auto | 0001 |
| 0014 | record_owner_equity | 0005 |
| 0015 | Penutupan periode (period_closings, close_month, close_year, reopen_period) | 0002 |
| 0016 | Hardening keamanan, indeks FK | 0003 |
| 0017 | Mode usaha F&B, save_recipe | 0006 |
| 0018 | Rekonsiliasi bank (tabel + RPC, finora.bank_write) | 0005 |
| 0019 | jakarta_today, reverse_journal_entry aman, void_invoice, kolom pembatalan | 0006, 0018 |
| 0020 | **NO-OP** (dulu koreksi data produksi; lihat di bawah) | — |
| 0021 | void_invoice mengikuti rantai pembalikan | 0019 |
| 0022 | **NO-OP** (dulu koreksi data produksi) | — |
| 0023 | **Belum diterapkan ke produksi.** Penjaga inventory_movements + perbarui create_sale/stock_in/adjust_stock | 0006, 0019 |
| 0024 | **Belum diterapkan ke produksi.** Pengerasan hak akses (cabut anon, audit_logs append-only, cabut TRUNCATE/TRIGGER/REFERENCES dari klien) | 0001 |
| 0025 | **Belum diterapkan ke produksi.** Hak akses minimal: jurnal manual hanya accountant+, RLS akun, penjaga `locked_until`, `adjust_stock` accountant+, tabel dan RPC permintaan opname | 0010, 0015, 0023, 0024 |
| 0026 | **Belum diterapkan ke produksi/staging.** Fitur waste: tabel `waste_logs` (hanya-tambah, RLS, penjaga trigger) dan RPC `record_waste` (owner/admin/accountant), `request_waste` (staf ke atas) dan `review_waste` (owner/admin/accountant) dengan tabel `waste_requests` ( jurnal Dr 6-1700 Beban Waste / Cr 1-1400, pergerakan stok `adjustment` negatif, satu transaksi; akun 6-1700 dibuat otomatis per usaha saat waste pertama) | 0023, 0025 |

## Aturan penulisan migrasi
1. Hanya perubahan skema/fungsi. **Koreksi data tidak boleh masuk `supabase/migrations/`** (lihat `supabase/data-fixes/README.md`).
2. Jangan mematikan trigger penjaga.
3. Gunakan `create or replace`, `if not exists`, `drop ... if exists` bila memungkinkan.
4. Jangan mengedit migrasi yang sudah diterapkan ke produksi. Pengecualian Phase 0: 0020 dan 0022 diganti no-op (lihat berikut).
5. Setiap migrasi baru harus lulus `scripts/db-test.sh all` (bangun dari kosong, tes, pemulihan, baseline, upgrade).

## 0020 dan 0022: prosedur kompatibilitas
Dua berkas ini memuat koreksi data khusus produksi (UUID bisnis, assert jumlah baris) dan membuat pembangunan database baru **gagal** (0022: "Diharapkan 2 jurnal, terbalik 0"; ini direproduksi pada 22 Des 2026 sebelum perbaikan).
- Isi asli diarsipkan **tanpa perubahan** di `supabase/data-fixes/2026-12-13_00{20,22}_*.sql`.
- Berkas di `supabase/migrations/` kini hanya `select 1;`. Nomor versi tetap, sehingga riwayat produksi (`20261213040722`, `20261213042416`) tetap cocok.
- Dampak ke produksi: tidak ada. Migrasi itu sudah tercatat diterapkan dan tidak dijalankan ulang oleh mekanisme yang mencocokkan versi. **Namun lihat peringatan ketidakcocokan versi di bawah.**
- Dampak ke database baru/staging: koreksi tidak berjalan.

## PERINGATAN: versi migrasi repo tidak cocok dengan catatan produksi
Berkas repo bernomor `0001_…`..`0026_…`, sedangkan catatan migrasi produksi memakai versi timestamp (mis. `20261213040722` untuk 0020; lihat `list_migrations`). Akibatnya `supabase db push` ke **produksi** akan menganggap semua berkas belum diterapkan dan mencoba menjalankannya. **Jangan memakai `supabase db push` ke produksi.** Terapkan migrasi baru satu per satu (SQL editor atau MCP `apply_migration`), atau lebih dulu rekonsiliasi riwayat dengan `supabase migration repair` (diuji di staging). Untuk project baru/staging `db push` aman karena riwayat kosong.

## Prosedur
### 1. Database kosong (lokal/CI)
```bash
export PGHOST=localhost PGUSER=postgres PGPASSWORD=...   # server Postgres 16 TERISOLASI
scripts/db-test.sh build        # buat 'finora_test': stub Supabase -> semua migrasi -> seed uji
scripts/db-test.sh all          # + tes SQL, pemulihan, baseline vs produksi, upgrade
```
`stub_supabase.sql` meniru skema `auth`, peran `anon/authenticated`, dan hak default Supabase. Hasil tidak boleh diarahkan ke layanan terkelola (skrip menolak host `*supabase*`, `*pooler*`, `*amazonaws*`, dan variabel `DATABASE_URL`).

### 2. Staging (project Supabase terpisah)
1. Buat project Supabase baru (jangan memakai produksi). 2. `supabase link --project-ref <staging>` lalu `supabase db push` (menerapkan 0001..terbaru; 0020/0022 no-op). 3. Verifikasi skema: jalankan `supabase/baseline/schema_signature_summary.sql` di SQL editor dan bandingkan dengan `scripts/db-test.sh signature`/`baseline`. 4. Jalankan `supabase/tests/post_upgrade_checks.sql` (hanya-baca). Tes `supabase/tests/*.sql` yang menulis (rollback-only) boleh dijalankan **hanya di staging**.

### 3. Produksi existing (hanya setelah persetujuan pemilik)
1. Pastikan backup (Supabase PITR/backup harian) dan catat versi migrasi saat ini (`supabase migration list`).
2. Uji dulu di staging yang berisi salinan data, atau minimal `scripts/db-test.sh upgrade`.
3. Terapkan satu migrasi per waktu (0023, 0024, lalu 0025) lewat SQL editor/`apply_migration` (BUKAN `db push`, lihat peringatan), di luar jam ramai.
4. Setelah tiap migrasi: `supabase/tests/post_upgrade_checks.sql` (semua baris harus 0/false), `supabase/tests/security_grants.sql` setelah 0024, dan uji manual satu penjualan, satu stok masuk, satu pembatalan faktur pada data uji.
5. Perbarui `supabase/baseline/production_reference.txt` (`applied_through` dan hash) setelah penerapan.

### 4. Pemulihan bila migrasi gagal
- Postgres menjalankan DDL secara transaksional: migrasi yang gagal di tengah **tidak** meninggalkan perubahan parsial (diuji: `scripts/db-test.sh recovery`). Bila memakai SQL editor, bungkus dalam `begin; ... commit;`.
- Bila migrasi berhasil tetapi menimbulkan masalah: gunakan migrasi perbaikan maju (roll-forward). Untuk 0023 pemulihan cepat: `drop trigger inventory_movements_guard on inventory_movements;` memulihkan perilaku lama (fungsi lama tetap kompatibel); untuk 0025: pulihkan tiga trigger/kebijakan lama (`drop trigger trg_business_settings_lock on business_settings;`, kebijakan `accounts_ins/accounts_upd` ke peran lama, fungsi `guard_journal_*` versi 0010) hanya dengan persetujuan; untuk 0024: `grant select, insert, update, delete on all tables in schema public to anon;` dan `grant insert, update, delete on audit_logs to authenticated;`. Keduanya hanya dilakukan dengan persetujuan.
- Kerusakan data: pulihkan dari backup Supabase (PITR) ke project baru, lalu bandingkan.

## Verifikasi skema (baseline)
`supabase/baseline/schema_signature.sql` menghasilkan daftar deterministik tabel, kolom, constraint, indeks, policy, trigger, fungsi (badan fungsi tanpa komentar, spasi dinormalkan), enum, dan hak tabel anon/authenticated. `schema_signature_summary.sql` meringkasnya per bagian (jumlah + hash). `production_reference.txt` berisi ringkasan produksi (diambil hanya-baca, 22 Des 2026, sampai 0022). `scripts/db-test.sh baseline` membangun DB kosong sampai 0022 dan mencocokkan: **hasil 22 Des 2026: 9 bagian identik**.

Catatan drift yang diketahui: komentar di dalam badan fungsi `void_invoice` berbeda antara berkas migrasi dan produksi (produksi diterapkan tanpa komentar); logika identik dan hash ternormalisasi sama.
