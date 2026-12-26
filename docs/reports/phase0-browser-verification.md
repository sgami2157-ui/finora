# Phase 0 — Verifikasi browser & aplikasi di staging

Tanggal: 2026-12-26 · Branch: `phase0-safety` · Produksi: tetap 69de5cd · PR #1: belum di-merge
Status yang dipakai: PASS / FAIL / BLOCKED / NOT VERIFIED. Tidak ada nilai secret dalam laporan ini.

## Ringkasan

| # | Item | Status |
|---|---|---|
| 1 | Vercel Preview memakai Supabase staging | **FAIL** |
| 1b | Tidak ada kredensial produksi di Preview | **FAIL** |
| 2 | Skenario browser per peran disiapkan (panduan manual di bawah) | PASS (dokumen saja) |
| 3 | Pengujian alur lewat browser (login, penjualan, pembelian, stok, opname, jurnal, periode) | **BLOCKED** |
| 4 | Pengujian pembatasan akses lewat browser | **BLOCKED** |
| 5 | Pemeriksaan error browser (console, network, sesi, validasi) | **BLOCKED** |
| 6 | Tidak ada data uji di produksi | PASS (tidak ada tulis ke produksi dalam tugas ini) |
| — | Pembatasan akses di level SQL (61 pemeriksaan, staging) | PASS (laporan sebelumnya, bukan uji browser) |

UI **belum teruji** di browser. Tidak ada klaim sebaliknya.

## 1. Konfigurasi Vercel (dibaca lewat Vercel MCP, tanpa dekripsi)

Proyek `finora` (`prj_rWMTnIAtVWaAJMQiUSzvDCdvpStn`) hanya punya 3 variabel lingkungan:
`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `NEXT_PUBLIC_APP_NAME`.
Ketiganya ditandai target **production + preview + development** (satu nilai untuk semua target, tanpa nilai khusus branch).

- Host `NEXT_PUBLIC_SUPABASE_URL` mengarah ke ref `ukhbdpuhotrvcllgqlbn` = **proyek produksi**. Claim `ref` pada anon key juga `ukhbdpuhotrvcllgqlbn`.
- Staging adalah `gdgldhfklihngxkzukob`. **Tidak ada** variabel yang menunjuk ke staging.
- Deployment Preview terbaru untuk `phase0-safety`: `dpl_5WE8utE6xTJ7CbcMZrxa7FoH5HPh` (commit 1634934, READY). Karena env di atas, Preview ini terhubung ke **database produksi**.

Akibat:
1. Menguji Preview saat ini = login dan menulis ke data produksi nyata (Warung Dua Saudara). **Dilarang oleh aturan proyek; pengujian tidak dilakukan.**
2. Kode di branch memanggil `request_stock_adjustment` / `review_stock_adjustment` yang belum ada di produksi (0025 belum diterapkan), sehingga fitur opname di Preview akan gagal.
3. Anon key bersifat publik (dirancang tertanam di frontend), tetapi tidak ada service key di env ini. Temuan: tidak ada secret rahasia terdeteksi di daftar env.

### Perbaikan yang disarankan (BELUM dilakukan, butuh persetujuan Anda)
Tambahkan variabel **khusus branch** `phase0-safety` (target Preview) untuk `NEXT_PUBLIC_SUPABASE_URL` = `https://gdgldhfklihngxkzukob.supabase.co` dan `NEXT_PUBLIC_SUPABASE_ANON_KEY` = publishable/anon key staging (dari Supabase Dashboard → Settings → API). Variabel production tidak diubah. Lalu redeploy Preview dan pastikan URL di Network tab hanya `gdgldhfklihngxkzukob.supabase.co`. Setelah itu status 1/1b menjadi PASS hanya bila bukti Network tab ada.

## 2. Mengapa pengujian browser BLOCKED
- Paket akun saat ini tidak menyertakan kontrol browser, dan tidak ada tool browser pada sesi ini.
- Staging tidak punya pengguna Auth (0 user); login nyata butuh akun uji.
- Preview belum mengarah ke staging (bagian 1).

## 3. Persiapan pengguna uji (di staging saja)
1. Dashboard staging → Authentication → Users → tambah 5 pengguna (email uji + kata sandi kuat; jangan dibagikan di chat/repo): owner, admin, accountant, staff, viewer.
2. Login sebagai owner di Preview (setelah env diperbaiki) dan buat bisnis lewat onboarding, atau minta saya menyiapkan lewat SQL.
3. Tambahkan anggota lain ke bisnis itu dengan peran masing-masing (halaman Tim/Anggota, atau SQL: `insert into business_members(business_id,user_id,role) ...` di staging).
4. Aktifkan "Confirm email" sesuai kebutuhan; pastikan Site URL/Redirect URL Preview terdaftar di Auth → URL Configuration staging.

## 4. Skenario uji manual (catat Pass/Fail + tangkapan layar + Network tab)

Sebelum mulai: buka DevTools (Console + Network), centang "Preserve log". Semua permintaan harus ke `gdgldhfklihngxkzukob.supabase.co`.

### A. Semua peran
| ID | Langkah | Hasil yang diharapkan |
|---|---|---|
| A1 | Login dengan kata sandi benar | Masuk ke dashboard, tanpa error console |
| A2 | Login kata sandi salah | Pesan galat jelas, tetap di halaman login |
| A3 | Buka halaman terlindungi tanpa login | Redirect ke login |
| A4 | Logout, tekan Back | Tidak menampilkan data; diminta login lagi |
| A5 | Refresh saat login | Sesi bertahan |
| A6 | Klik semua menu navigasi | Tidak ada 4xx/5xx di Network, tidak ada error console |

### B. Owner / Admin / Accountant (alur penuh)
| ID | Langkah | Hasil yang diharapkan |
|---|---|---|
| B1 | Buat rekening kas | Muncul di daftar; jurnal saldo awal bila ada |
| B2 | Pembelian/stok masuk produk | Stok & nilai bertambah; jurnal otomatis seimbang |
| B3 | Penjualan tunai + kredit | Stok berkurang, HPP terjurnal, piutang tercatat |
| B4 | Jurnal manual (seimbang) → posting | Status posted; tampil di Buku Besar |
| B5 | Jurnal manual tidak seimbang | Ditolak dengan pesan |
| B6 | Reversal jurnal | Jurnal pembalik posted; asal berstatus reversed |
| B7 | Laporan (Laba Rugi, Neraca, Neraca Saldo) | Angka cocok dengan jurnal |
| B8 | Tutup bulan (owner/admin) bulan lalu | Periode terkunci; jurnal di periode itu ditolak |
| B9 | Buka kembali periode (hanya owner, alasan ≥5 huruf) | Terbuka; tercatat di riwayat penutupan |
| B10 | Admin/accountant coba buka periode | Ditolak |
| B11 | Accountant/admin/owner setujui permintaan opname | Penyesuaian stok + jurnal ADJ terposting; status approved |
| B12 | Tolak permintaan opname | Status rejected, stok tidak berubah |

### C. Staff
| ID | Langkah | Hasil yang diharapkan |
|---|---|---|
| C1 | Penjualan, stok masuk, pembayaran, transfer | Berhasil (jurnal otomatis tetap tercipta) |
| C2 | Buka halaman Jurnal, coba buat jurnal manual | Tombol disembunyikan atau ditolak dengan pesan |
| C3 | Ubah/tambah akun di Bagan Akun | Ditolak |
| C4 | Penyesuaian stok | Form berubah menjadi "Ajukan opname"; tidak langsung memposting |
| C5 | Ajukan opname | Muncul sebagai pending; stok belum berubah |
| C6 | Coba setujui permintaan | Tidak ada tombol atau ditolak |
| C7 | Tutup/buka periode | Ditolak |

### D. Viewer
| ID | Langkah | Hasil yang diharapkan |
|---|---|---|
| D1 | Lihat dashboard, laporan, produk | Dapat dibaca |
| D2 | Coba penjualan/stok/jurnal/opname | Semua ditolak, tidak ada perubahan data |

### E. Error browser
Catat: error Console, respons 401/403/4xx/5xx di Network, pesan RLS/otorisasi Supabase, validasi form (kosong, negatif, tanggal salah), dan redirect saat sesi kedaluwarsa (hapus cookie lalu navigasi).

## 5. Yang sudah terbukti (bukan browser)
- Staging: skema sama dengan DB uji lokal setelah 0023–0025 (9/9 hash).
- Matriks peran SQL, 61 pemeriksaan, PASS di staging dengan simulasi klaim JWT, lalu rollback (lihat `docs/STAGING.md`).
- CI GitHub Actions (web + database) hijau pada commit 822f40c.

Semua ini bukan bukti bahwa UI berjalan; status UI tetap NOT VERIFIED sampai skenario di atas dijalankan.

## 6. Langkah berikutnya (butuh keputusan Anda)
1. Setujui penambahan env Preview khusus branch ke staging (bagian 1), atau lakukan sendiri di Vercel.
2. Buat 5 pengguna uji di staging.
3. Jalankan skenario bagian 4 (atau beri akses browser/paket yang mendukung), kirim hasilnya; laporan ini saya perbarui dengan bukti.
