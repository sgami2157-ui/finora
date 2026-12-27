# Tinjauan keamanan (Phase 0, 22 Des 2026)

Sumber: pembacaan katalog produksi (hanya-baca), tes pada DB terisolasi, dan pembacaan kode. Tidak ada perubahan pada produksi.

## Ringkasan temuan
| # | Temuan | Tingkat | Status |
|---|---|---|---|
| S-1 | `inventory_movements` dapat ditulis langsung oleh staff (RLS ok, tanpa trigger) | Tinggi | **Diperbaiki di kode (0023), belum diterapkan** |
| S-2 | `anon` punya SELECT/INSERT/UPDATE/DELETE pada 25 tabel public (default Supabase); hanya RLS yang menahan | Sedang | **0024, belum diterapkan** |
| S-3 | `authenticated` punya INSERT/UPDATE/DELETE pada `audit_logs` (diblokir RLS saja) | Sedang | **0024, belum diterapkan** |
| S-4 | Fungsi trigger `period_closings_immutable` dapat dieksekusi `anon` | Rendah | **0024, belum diterapkan** |
| S-5 | **Staff dapat mengubah nama/kode/status aktif akun bagan akun** lewat RLS `accounts_upd` (tipe akun dibatasi constraint) | Tinggi — perlu keputusan | **Belum diubah** (lihat Keputusan) |
| S-6 | Staff dapat membuat jurnal manual dan menyesuaikan stok | Sedang — perlu keputusan | Belum diubah |
| S-10 | **Owner dan admin dapat mengubah/menghapus `business_settings.locked_until` langsung lewat API** (RLS `settings_update`), melewati `close_month`/`reopen_period` yang mewajibkan alasan dan mencatat riwayat. Admin sehingga dapat membuka periode terkunci diam-diam padahal `reopen_period` khusus owner | Tinggi — perlu keputusan | **Belum diubah** |
| S-7 | Leaked Password Protection mati | Sedang | **Manual (dashboard)** |
| S-8 | Tidak ada rate limiting aplikasi | Sedang | **Manual/rencana** |
| S-9 | `create_business`, `is_member` SECURITY DEFINER dapat dieksekusi pengguna login | Info | Disengaja (onboarding, evaluasi RLS); diizinkan dalam daftar di `security_grants.sql` |

## Yang sudah baik (diverifikasi)
- RLS aktif di 26/26 tabel `public`; tidak ada tabel tanpa RLS.
- Semua fungsi aplikasi ber-`search_path` tetap (`security_grants.sql` pada DB uji; dan query hanya-baca pada produksi: 0 fungsi tanpa search_path).
- SECURITY DEFINER hanya: `create_business`, `is_member`, `handle_new_user`, `write_audit`.
- Semua RPC uang SECURITY INVOKER (tunduk RLS); tabel keuangan dijaga trigger berbendera (`fin_write`, `stock_write`, `bank_write`, `void_write`).
- Service-role key hanya di `src/lib/supabase/server.ts` (fungsi server khusus) dan `src/app/api/cron/notify/route.ts` (dilindungi `CRON_SECRET`); tidak ada di kode klien. Tidak ada kunci di repositori (hanya nama variabel di `.env.example`).
- Token Google Drive dienkripsi (`TOKEN_ENCRYPTION_KEY`), kolom token tidak dapat dibaca klien (hak kolom).

## Waste (0026)
`record_waste`: hanya owner/admin/accountant; `waste_logs` tanpa UPDATE/DELETE/TRUNCATE untuk pengguna, INSERT hanya lewat bendera `finora.waste_write`. Diuji `supabase/tests/waste.sql`. Staf mengajukan lewat `request_waste`; `waste_requests` hanya diproses lewat `review_waste` (owner/admin/accountant, bendera `finora.waste_review`), meniru alur opname.

## Matriks peran (setelah 0025; diuji `role_matrix.sql`, 61 pemeriksaan, dan `adversarial_guards.sql`)
| Operasi | owner | admin | accountant | staff | viewer |
|---|---|---|---|---|---|
| Baca data bisnis | ya | ya | ya | ya | ya |
| create_product, stock_in, create_sale, record_payment, record_transfer (jurnal otomatisnya tetap tercatat) | ya | ya | ya | ya | tidak |
| Jurnal manual: `create_journal_entry`, INSERT/UPDATE `journal_entries`/`journal_lines`, `post_journal_entry`, `reverse_journal_entry` (S-6) | ya | ya | ya | **tidak** | tidak |
| `adjust_stock` (posting penyesuaian stok) | ya | ya | ya | **tidak** | tidak |
| `request_stock_adjustment` (permintaan/hasil hitung) | ya | ya | ya | ya | tidak |
| `review_stock_adjustment` (setujui/tolak, memposting lewat `adjust_stock`) | ya | ya | ya | tidak | tidak |
| Tambah/ubah nama, kode, tipe, aktif akun; `create_cash_account` (S-5) | ya | ya | ya | **tidak** | tidak |
| void_invoice, record_owner_equity, rekonsiliasi bank | ya | ya | ya | tidak | tidak |
| close_month, close_year | ya | ya | tidak | tidak | tidak |
| reopen_period (resmi, beralasan, tercatat di `period_closings`) | ya | tidak | tidak | tidak | tidak |
| Ubah/hapus `locked_until` langsung (S-10) | **tidak** | **tidak** | tidak | tidak | tidak |
| Ubah `business_members` | ya | tidak | tidak | tidak | tidak |
| TRUNCATE tabel mana pun, tulis langsung `audit_logs` | tidak | tidak | tidak | tidak | tidak |
Baris tebal = perubahan dari 0025. Mekanisme: penjaga trigger + bendera transaksi-lokal (`finora.journal_ctx`, `finora.period_write`, `finora.stock_review`, plus `finora.stock_write` dari 0023), RLS `accounts`, dan RPC dengan pemeriksaan peran. Bendera hanya diatur oleh fungsi terdaftar (tes memeriksa daftar putih) dan direset di akhir jendelanya.

### Perubahan perilaku yang harus diketahui pemilik
- Staf yang membuka "Hitung ulang" di halaman Produk kini mengirim *permintaan*; stok dan jurnal baru berubah setelah owner/admin/akuntan menyetujui (panel "Permintaan penyesuaian stok").
- Staf tidak dapat menambah rekening kas/bank (`create_cash_account`, karena membuat akun) maupun membalik jurnal. Jika toko ingin staf menambah rekening, itu keputusan terpisah.
- `record_transfer` tetap boleh untuk staf (perilaku lama dipertahankan); ini keputusan yang dapat diperketat.
- Operasi di SQL editor/service role (tanpa JWT pengguna) tidak terkena pemeriksaan peran jurnal/`locked_until`; itu jalur administrator database, bukan klien.

## Keputusan pemilik
S-5, S-6, S-10, opname: **diimplementasikan di 0025 sesuai instruksi Final Review** (belum diterapkan ke produksi). Masih menunggu persetujuan: menerapkan 0023, 0024, 0025 ke produksi (lihat `docs/DATABASE.md`).

## Langkah manual dashboard (belum dilakukan)
1. Supabase → Authentication → Policies/Password security: **aktifkan Leaked Password Protection**.
2. Supabase → Auth → Rate limits: tinjau batas login/OTP/pendaftaran; Vercel → Firewall: tambah aturan rate limit untuk `/api/*` dan halaman login.
3. Supabase → Database → Backups: pastikan backup harian/PITR aktif sebelum menerapkan migrasi.
4. Buat project Supabase **staging** terpisah untuk menguji migrasi.
5. Vercel → Environment Variables: pastikan `SUPABASE_SERVICE_ROLE_KEY`, `CRON_SECRET`, `TOKEN_ENCRYPTION_KEY`, `VAPID_PRIVATE_KEY`, `GOOGLE_CLIENT_SECRET` hanya di tingkat server dan tidak berawalan `NEXT_PUBLIC_`.
6. GitHub → Settings: aktifkan secret scanning dan proteksi branch `main` (wajib CI lulus).
