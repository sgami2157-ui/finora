# Tes database (rollback-only)

Jalankan di SQL editor Supabase atau lewat `psql`. Setiap file memakai transaksi yang **selalu di-rollback**, sehingga tidak ada data yang tersimpan.
Hasil yang diharapkan: pesan error berawalan `ROLLBACK_OK` yang memuat ringkasan; baris `LOLOS(BUG)` atau `DITOLAK(BUG)` berarti tes gagal.

| File | Menguji |
|---|---|
| `financial_guards.sql` | Faktur/pembayaran tidak bisa diubah langsung lewat API; alur sah (create_invoice, record_payment) tetap jalan |
| `cashflow_reconciles.sql` | Saldo akhir laporan arus kas = saldo akun kas/bank di buku besar |
| `ledger_reconciles.sql` | Saldo akhir buku besar tiap akun = `account_balances` |
| `stock_integrity.sql` | Stok hanya berubah lewat fungsi; HPP rata-rata tertimbang dan jurnal HPP |

Tes aplikasi (logika murni): `npm test`.

- `owner_equity.sql` — setoran modal & penarikan pemilik: saldo kas, Modal, Prive, jurnal seimbang, input tidak valid ditolak.
- `period_closing.sql` — kunci bulan, tutup tahun, laporan & neraca tetap benar, buka kembali membalik penutupan, riwayat tidak bisa diubah.

- `fnb_recipes.sql` — mode usaha dan RPC `save_recipe` (atomik, validasi, tidak mengubah jurnal). Rollback-only; membuat produk uji di dalam transaksi.

- `bank_reconciliation.sql` — rekonsiliasi bank: impor, cocok otomatis (hanya pasangan tunggal), jurnal dari mutasi, residual = 0, selisih tanpa catatan ditolak, penjaga tulis langsung, baris terkunci, riwayat tak berubah. Rollback-only. Catatan: bendera `finora.bank_write` bertahan sepanjang transaksi, jadi tes mematikannya sebelum menguji tulis langsung.

- `void_invoice.sql` — tanggal pembalik >= jurnal asli dan default WIB, jurnal terhubung diblokir, Batalkan faktur (penjualan + HPP + stok, pembelian ditolak saat stok terpakai), kasus pembalikan sebagian, kasus rantai pembalikan (dibalik lalu dibalik lagi), penjaga kolom pembatalan, saldo kembali, jurnal seimbang. Rollback-only.
