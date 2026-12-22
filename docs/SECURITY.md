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

## Matriks peran (perilaku SAAT INI, diuji `role_matrix.sql`)
| Operasi | owner | admin | accountant | staff | viewer |
|---|---|---|---|---|---|
| Baca data bisnis | ya | ya | ya | ya | ya |
| create_product, stock_in, create_sale | ya | ya | ya | ya | tidak |
| create_journal_entry (jurnal manual), adjust_stock | ya | ya | ya | **ya** | tidak |
| void_invoice, record_owner_equity, rekonsiliasi bank | ya | ya | ya | tidak | tidak |
| close_month, close_year | ya | ya | tidak | tidak | tidak |
| reopen_period | ya | tidak | tidak | tidak | tidak |
| Ubah `business_members` | ya | tidak | tidak | tidak | tidak |
| Ubah `locked_until` langsung (melewati reopen_period) | **ya** | **ya** | tidak | tidak | tidak |
| Ubah nama/kode/aktif akun bagan akun | ya | ya | ya | **ya** | tidak |
(Baris tebal = perilaku yang perlu dikonfirmasi pemilik.)

## Keputusan yang diminta dari pemilik (tidak diubah tanpa persetujuan)
1. **S-5 (disarankan):** batasi UPDATE/INSERT/DELETE `accounts` untuk staff (hanya owner/admin/accountant). Draf: ganti kebijakan `accounts_ins`/`accounts_upd` ke peran `owner, admin, accountant`. Perlu dicek bahwa UI tidak membuat akun lewat staff.
2. **S-6:** apakah staff boleh jurnal manual dan penyesuaian stok? Disarankan membatasi `create_journal_entry` (kind 'general' manual) dan `adjust_stock` ke accountant ke atas, karena memengaruhi laba.
3. **S-10 (disarankan):** tambahkan trigger penjaga pada `business_settings` sehingga `locked_until` hanya dapat berubah lewat `close_month`/`close_year`/`reopen_period` (bendera transaksi lokal, pola yang sama). Perlu migrasi baru dan tes; belum dibuat karena mengubah perilaku keamanan produksi.
4. Setuju menerapkan 0023 lalu 0024 ke produksi (lihat `docs/DATABASE.md`).

## Langkah manual dashboard (belum dilakukan)
1. Supabase → Authentication → Policies/Password security: **aktifkan Leaked Password Protection**.
2. Supabase → Auth → Rate limits: tinjau batas login/OTP/pendaftaran; Vercel → Firewall: tambah aturan rate limit untuk `/api/*` dan halaman login.
3. Supabase → Database → Backups: pastikan backup harian/PITR aktif sebelum menerapkan migrasi.
4. Buat project Supabase **staging** terpisah untuk menguji migrasi.
5. Vercel → Environment Variables: pastikan `SUPABASE_SERVICE_ROLE_KEY`, `CRON_SECRET`, `TOKEN_ENCRYPTION_KEY`, `VAPID_PRIVATE_KEY`, `GOOGLE_CLIENT_SECRET` hanya di tingkat server dan tidak berawalan `NEXT_PUBLIC_`.
6. GitHub → Settings: aktifkan secret scanning dan proteksi branch `main` (wajib CI lulus).
