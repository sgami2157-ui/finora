# Status fitur dan rencana

Legenda: ✅ ada dan teruji (tes yang dijalankan) · 🟡 ada, belum terverifikasi penuh · ◐ sebagian · ⬜ belum ada

## Sudah ada
| Area | Status | Bukti |
|---|---|---|
| Jurnal double-entry, posting, penjaga, pembalikan | ✅ | `rls_test.sql`, `void_invoice.sql`, `accounting.test.ts` |
| Batalkan faktur (rantai pembalikan, stok kembali) | ✅ DB / 🟡 UI | `void_invoice.sql`; tombol belum dicoba dengan login nyata |
| Penjualan banyak produk + HPP otomatis, stok masuk, penyesuaian | ✅ | `stock_integrity.sql`, `inventory_movement_guard.sql` |
| Penjaga pergerakan stok (0023) | ✅ pada DB uji / belum diterapkan ke produksi | `inventory_movement_guard.sql` (dibuktikan gagal tanpa trigger) |
| Arus kas, buku besar, neraca saldo, laba rugi, neraca | ✅ | `cashflow_reconciles.sql`, `ledger_reconciles.sql`, `period.test.ts` |
| Filter laporan harian/bulanan/rentang + laba kumulatif | ✅ logika / 🟡 tampilan | `period.test.ts` |
| Penutupan bulan/tahun, kunci periode, buka kembali | ✅ | `period_closing.sql` |
| Setoran modal / prive | ✅ | `owner_equity.sql` |
| Rekonsiliasi bank (impor CSV) | ✅ DB / 🟡 format CSV bank nyata | `bank_reconciliation.sql`, `bankcsv.test.ts` |
| Kas & bank, pembelian, biaya, piutang/utang, pelanggan/pemasok | 🟡 | RPC diuji; UI tanpa tes e2e |
| Resep F&B (saran takaran, hitung biaya) | ◐ | `fnb_recipes.sql`; tidak memotong stok, tidak membentuk HPP |
| Log audit, 2FA TOTP, IdleGuard, push, PWA/APK, backup Google Drive | 🟡 | belum ada tes otomatis |
| Tema terang/gelap, UI responsif | 🟡 | diverifikasi lewat mockup/tangkapan layar |
| Matriks peran | ✅ (perilaku terdokumentasi) | `role_matrix.sql`; beberapa perilaku perlu keputusan (`docs/SECURITY.md`) |

## Migrasi
Lihat tabel di `docs/DATABASE.md` (0001–0022 di produksi; 0023–0024 siap, belum diterapkan).

## Phase 0 (Engineering & Database Safety) — status
Lihat laporan Phase 0 dan `CHANGELOG.md` (Belum dirilis). Item yang masih BLOCKED/NOT VERIFIED: CI belum dijalankan di GitHub, lockfile belum ada, lint/typecheck/build belum dijalankan di sandbox (tanpa jaringan), 0023–0024 belum diterapkan ke produksi.

## Belum dikerjakan (fase berikutnya, menunggu persetujuan)
Stok bahan baku dan penjualan berbasis resep, waste, konsumsi karyawan, kasbon, opname terstruktur, rekonsiliasi laci kas, laporan selisih buku besar vs stok, retur, pajak, FIFO, UI peran, tes e2e, region fungsi `sin1`, migrasi halaman CSS lama ke Tailwind.
