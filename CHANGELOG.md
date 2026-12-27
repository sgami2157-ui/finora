# Catatan rilis FINORA

## Belum dirilis — Phase 0: Engineering & Database Safety (22 Des 2026, branch `phase0-safety`)

### Phase 0 Final Review (belum diterapkan ke produksi)
- **Preset menu F&B baru (tanpa migrasi, tanpa harga bawaan):** Ayam Bakar, Tahu Goreng, Tempe Goreng, Lalapan + Sambal, Sate Ati/Kulit/Ceker/Kepala Ayam (Pecel Lele sudah ada dan juga mengenali "lele"). Takaran adalah perkiraan umum yang dapat diedit; harga diisi pengguna sendiri.
- **0026 waste:** tab Waste di halaman Produk. Owner/admin/accountant mencatat langsung (`record_waste`): stok berkurang pada modal rata-rata, jurnal Beban Waste/Persediaan otomatis, ringkasan bulanan per alasan. Staf mengajukan (`request_waste`) dan owner/admin/accountant menyetujui atau menolak (`review_waste`). Log waste tidak dapat diubah. Waste bahan resep belum didukung karena bahan belum punya stok.
- **0025 hak akses minimal:** jurnal manual hanya owner/admin/accountant (S-6, juga menutup INSERT/UPDATE langsung ke tabel jurnal); akun hanya owner/admin/accountant (S-5); `business_settings.locked_until` hanya lewat `close_month`/`close_year`/`reopen_period` (S-10); `adjust_stock` accountant+; tabel `stock_adjustment_requests` + RPC `request_stock_adjustment`/`review_stock_adjustment`.
- **0024:** ditambah pencabutan TRUNCATE/TRIGGER/REFERENCES dari anon/authenticated.
- UI Produk: staf mengirim permintaan penyesuaian; panel persetujuan untuk owner/admin/akuntan.
- Tes baru: `adversarial_guards.sql`, `role_matrix.sql` diperluas (61 pemeriksaan, dibuktikan dengan mutasi), `supabase/clone/clone_snapshot.sql`; skrip `scripts/clone-compat.sh`; CI hanya `npm ci`; workflow `Buat lockfile`.

Belum diterapkan ke produksi dan belum dideploy. Migrasi baru: 0023 (penjaga `inventory_movements`), 0024 (pengerasan hak akses). Migrasi 0020 dan 0022 diganti no-op (isi asli diarsipkan di `supabase/data-fixes/`). Baru: `scripts/db-test.sh` (bangun dari kosong, tes SQL, pemulihan, baseline vs produksi, upgrade), baseline skema, CI (`.github/workflows/ci.yml`), ESLint, tes `inventory_movement_guard`, `role_matrix`, `security_grants`; perbaikan dua tes SQL basi (`rls_test`, `period_closing`); dokumentasi diperbarui. Versi aplikasi tetap 3.6.2.

## 3.6.2 — 2026-12-20
Laporan Keuangan: baris laba sebelum periode dan laba kumulatif agar Laba Rugi (periode) dapat direkonsiliasi dengan Neraca/Neraca Saldo (akumulasi).

## 3.6.1 — 2026-12-13
Batalkan faktur menelusuri rantai pembalikan (jurnal yang dibalik lalu dibalik lagi tidak lagi terlewat); koreksi sisa jurnal aktif INV-202612-025A8C (migrasi 0021, 0022).

## 3.6.0 — 2026-12-13
Tanggal pembalik memakai WIB dan tidak mendahului jurnal asli; jurnal terhubung faktur/pembayaran/stok tidak bisa dibalik sendirian; fitur Batalkan faktur (void_invoice); koreksi data DB9923 dan 025A8C. Migrasi `0019_safe_reversal_void_invoice.sql`, `0020_fix_reversal_dates_025a8c.sql`.

## 3.5.0 — 2026-12-06
Laporan Keuangan: pemilih periode Harian/Bulanan/Rentang + tombol cepat; Laba Rugi dan Arus Kas hanya periode terpilih; kartu Kas bersih periode; validasi tanggal.

## 3.4.1 — 2026-12-04
Cetak/PDF dari HP tidak memotong kolom kanan tabel (aturan tabel-geser layar HP ikut berlaku saat cetak); Buku Besar memakai lebar kolom tetap.

## 3.4.0 — 2026-12-02
Rekonsiliasi Bank: impor CSV, cocok otomatis/manual, jurnal dari mutasi, selisih dari buku besar, riwayat terkunci. Migrasi `0018_bank_reconciliation.sql`.

## 3.3.0 — 2026-12-02
Tabel menjadi kartu di HP; hover hanya untuk perangkat hover.

## 3.2.0 — 2026-12-01
Dialog konfirmasi shadcn menggantikan confirm() browser; Neraca Saldo TanStack; toast hasil tindakan.

## 3.1.0 — 2026-11-30
Perbaikan tema terang (hilang pada 3.0.0); tabel TanStack di sembilan daftar; penyelarasan kartu, lencana, tombol, tabel, menu.

## 3.0.0 — 2026-11-30
Desain baru tahap 1: palet navy terang-dulu, Inter, Tailwind + komponen shadcn, Recharts, TanStack Table, transisi halaman, skeleton, layar error.

## 2.5.0 — 2026-11-29
Perbaikan tampilan HP: filter Transaksi, input tanggal iOS, tabel tidak terpotong, respons sentuh.

## 2.4.0 — 2026-11-29
Aplikasi terpasang selalu sinkron dengan web utama: pemberitahuan versi baru, status koneksi, tombol pasang, panel Aplikasi di Pengaturan, cache aset statis, halaman cadangan APK.

## 2.3.0 — 2026-11-25
Mode Makanan & Minuman: saran takaran bahan per porsi (11 menu umum), biaya per porsi, harga jual saran, rencana bahan, resep tersimpan (migrasi 0017, RPC save_recipe).

## 2.2.0 — 2026-11-24
Pintasan keyboard (? dan g+huruf); tautan lewati ke konten; dropdown/checkbox seragam.

## 2.1.0 — 2026-11-23
Halaman pemulihan kata sandi (/reset-password); notifikasi sukses beranimasi setelah transaksi; simulasi di halaman awal.

## 2.0.0 — 2026-11-21
**Keamanan:** 2FA TOTP opsional; keluar dari semua perangkat; keluar otomatis saat tidak aktif; kata sandi ≥10 karakter; header HSTS/Permissions-Policy/CSP dasar/COOP/CORP; Log Aktivitas; penutupan periode terkunci di database.
**Akuntansi:** Tutup Buku bulanan/tahunan; setor modal & prive; buku besar saldo berjalan; laporan arus kas.
**UI/UX:** mode terang/gelap; pencarian global; bilah atas tunggal; grafik tren & komposisi; animasi halus (menghormati reduced-motion); cetak A4 + struk thermal 80/58 mm.
**Integrasi:** Google Drive (cadangan/dokumen), notifikasi push, pembungkus Android (TWA).

## 1.0.0
Rilis pertama: pembukuan double-entry, faktur, produk & stok, laporan, dokumen.
