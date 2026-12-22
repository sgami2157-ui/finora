# Koreksi data khusus produksi (BUKAN migrasi skema)

Folder ini menyimpan koreksi data satu kali yang **sudah diterapkan** ke produksi dan tidak boleh dijalankan otomatis di database lain.
Berkas di sini **tidak** dibaca oleh `supabase db push`, `supabase db reset`, maupun `scripts/db-test.sh`.

| Berkas | Diterapkan | Isi |
|---|---|---|
| `2026-12-13_0020_fix_reversal_dates_025a8c.sql` | 13 Des 2026 (produksi) | Mengubah tanggal 4 jurnal pembalik INV-202612-025A8C dari 12 ke 13 Des (trigger penjaga dimatikan sementara dalam satu transaksi). Isi asli, tidak diubah. |
| `2026-12-13_0022_fix_void_025a8c_residual.sql` | 13 Des 2026 (produksi) | Membalik 2 jurnal aktif sisa faktur yang sudah dibatalkan. Isi asli, tidak diubah. |

Berkas bernomor sama di `supabase/migrations/` kini no-op agar database baru dapat dibangun, sementara nomor versinya tetap cocok dengan riwayat migrasi produksi.

## Aturan untuk koreksi data berikutnya
1. Jangan taruh koreksi data di `supabase/migrations/`. Taruh di folder ini dengan awalan tanggal, dan beri tahu pemilik sebelum dijalankan.
2. Jangan mematikan trigger penjaga. Gunakan jalur resmi (`reverse_journal_entry`, `void_invoice`, penyesuaian baru). Bila memang tidak ada jalur resmi, buat fungsi koreksi resmi yang tercatat di audit log, bukan `disable trigger`.
3. Tulis sebagai skrip berparameter (ID bisnis diberikan saat dijalankan, bukan hardcode) dengan pemeriksaan sebelum/sesudah dan assert yang membatalkan transaksi bila hasil tidak sesuai.
4. Uji lebih dulu pada salinan/staging; jalankan di produksi hanya dengan persetujuan eksplisit pemilik.
