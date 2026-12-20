/** Versi aplikasi dan catatan rilis. Hanya memuat hal yang benar-benar sudah ada di kode. */
export const APP_VERSION = "3.6.2";

export type Release = { version: string; date: string; title: string; groups: { label: string; items: string[] }[] };

export const RELEASES: Release[] = [
  {
    version: "3.6.2", date: "2026-12-20", title: "Laporan: rekonsiliasi laba periode dan kumulatif",
    groups: [
      { label: "Perbaikan", items: [
        "Laba Rugi kini menampilkan baris \"Laba (rugi) sebelum periode ini\" dan \"Laba bersih kumulatif\" bila ada hasil usaha di luar periode terpilih, sehingga cocok dengan Neraca dan Neraca Saldo yang bersifat akumulasi.",
        "Keterangan Neraca Saldo menyebut bahwa angkanya akumulasi sejak awal.",
      ] },
    ],
  },
  {
    version: "3.6.1", date: "2026-12-13", title: "Batalkan faktur mengikuti rantai pembalikan",
    groups: [
      { label: "Perbaikan", items: [
        "Batalkan faktur kini membalik jurnal aktif terakhir pada rantai pembalikan. Sebelumnya, jurnal yang sudah dibalik lalu dibalik lagi terlewat dan meninggalkan kas dan penjualan ganda.",
        "Koreksi data: sisa jurnal aktif INV-202612-025A8C (Rp 36.000, 13 Des) sudah dibalik; saldo 13 Des kembali Rp 0.",
      ] },
    ],
  },
  {
    version: "3.6.0", date: "2026-12-13", title: "Pembalikan jurnal yang aman",
    groups: [
      { label: "Perbaikan", items: [
        "Jurnal pembalik kini bertanggal hari ini menurut WIB dan tidak pernah lebih awal dari jurnal aslinya. Sebelumnya, antara pukul 00.00 dan 07.00 WIB tanggalnya mundur sehari dan menggeser laporan harian.",
        "Tanggal \"hari ini\" pada rekonsiliasi bank juga memakai WIB, sehingga tanggal hari ini tidak lagi ditolak sebagai masa depan di dini hari.",
        "Jurnal yang terhubung dengan faktur, pembayaran, atau stok tidak lagi bisa dibalik sendirian dari halaman Jurnal; cara ini membuat Piutang Usaha negatif dan stok tidak kembali.",
      ] },
      { label: "Fitur baru", items: [
        "Tombol Batalkan faktur di halaman faktur: membalik jurnal faktur, pembayaran, dan HPP, mengembalikan stok, lalu menandai faktur batal, semuanya dalam satu transaksi. Alasan wajib diisi. Pembelian yang stoknya sudah terpakai ditolak.",
      ] },
      { label: "Koreksi data", items: [
        "INV-202612-DB9923 (Rp 15.000) dibatalkan penuh sehingga Piutang Usaha kembali Rp 0.",
        "Tanggal empat jurnal pembalik INV-202612-025A8C (Rp 36.000) dikoreksi ke 13 Des 2026. Nilainya tidak berubah.",
      ] },
    ],
  },
  {
    version: "3.5.0", date: "2026-12-06", title: "Laporan per hari atau bulan",
    groups: [
      { label: "Fitur baru", items: [
        "Laporan Keuangan punya pemilih periode: Harian (dengan tombol hari sebelumnya/berikutnya), Bulanan, atau Rentang, plus tombol cepat Hari ini, Kemarin, Bulan ini, Bulan lalu, Tahun ini.",
        "Laba Rugi dan Arus Kas hanya menghitung periode yang dipilih; Neraca tetap posisi per tanggal akhir (akumulasi). Keterangan ini ditulis jelas di tiap panel.",
        "Kartu baru \"Kas bersih periode\" (uang masuk dikurangi keluar) di ringkasan laporan.",
        "Tanggal yang rusak atau terbalik di alamat halaman tidak lagi menimbulkan galat: dipakai periode bawaan atau ditukar otomatis.",
      ] },
    ],
  },
  {
    version: "3.4.1", date: "2026-12-04", title: "Perbaikan cetak di HP",
    groups: [
      { label: "Perbaikan", items: [
        "Cetak / simpan PDF dari HP tidak lagi memotong kolom di sisi kanan (Buku Besar kehilangan Keterangan, Debit, Kredit, Saldo). Nomor referensi panjang kini patah baris dan keenam kolom muat di halaman.",
        "Perbaikan yang sama berlaku untuk tabel cetak lain (Laporan Keuangan, Faktur).",
      ] },
    ],
  },
  {
    version: "3.4.0", date: "2026-12-02", title: "Rekonsiliasi Bank",
    groups: [
      { label: "Fitur baru", items: [
        "Menu Rekonsiliasi Bank: impor CSV rekening koran (format Indonesia/internasional, kolom Debit-Kredit atau Jumlah), cocokkan otomatis hanya bila pasangannya tunggal, cocokkan manual, atau buat jurnal dari mutasi (biaya admin, bunga).",
        "Selisih dihitung langsung dari buku besar: saldo bank dibandingkan saldo buku, ditambah mutasi yang belum di buku dan dikurangi transaksi buku yang belum di bank.",
        "Rekonsiliasi yang diselesaikan mengunci mutasi yang sudah cocok dan tidak dapat diubah. Selisih yang tersisa wajib diberi catatan.",
      ] },
      { label: "Keamanan data", items: [
        "Tabel mutasi dan riwayat hanya bisa diubah lewat fungsi database (bukan langsung dari browser); peran pemilik, admin, atau akuntan.",
      ] },
    ],
  },
  {
    version: "3.3.0", date: "2026-12-02", title: "Tabel nyaman di HP",
    groups: [
      { label: "Tampilan", items: [
        "Di HP, tabel (Transaksi, Penjualan, Pembelian, Biaya, Jurnal, Buku Besar, Produk, Kas, Neraca Saldo) tampil sebagai kartu tanpa scroll samping, dengan pilihan Urutkan.",
        "Efek hover tidak lagi menempel di layar sentuh (menu samping, tombol, kartu).",
      ] },
    ],
  },
  {
    version: "3.2.0", date: "2026-12-01", title: "Dialog konfirmasi dan Neraca Saldo",
    groups: [
      { label: "Tampilan", items: [
        "Konfirmasi tindakan sensitif (balik jurnal, sembunyikan pelanggan/produk, hapus dokumen, putuskan Drive, matikan 2FA, keluar dari semua perangkat) memakai dialog yang bisa diakses keyboard, bukan jendela bawaan browser.",
        "Neraca Saldo memakai TanStack Table dengan baris Total yang selalu terlihat dan urut per kode akun.",
        "Pesan hasil balik jurnal dan putus Drive tampil sebagai toast.",
      ] },
    ],
  },
  {
    version: "3.1.1", date: "2026-11-30", title: "Dokumentasi sistem desain",
    groups: [{ label: "Pengembangan", items: ["Dokumen sistem desain: token, komponen, dan aturan migrasi Tailwind (docs/DESIGN_SYSTEM.md)."] }],
  },
  {
    version: "3.1.0", date: "2026-11-30", title: "Desain baru tahap 2: tabel dan tema terang",
    groups: [
      { label: "Perbaikan", items: ["Tema terang kini benar-benar aktif dan tombol tema berfungsi di semua halaman (pada 3.0.0 tampilan tertahan gelap)."] },
      { label: "Tampilan", items: [
        "Tabel Penjualan, Pembelian, Biaya, Jurnal, Pelanggan & Pemasok, Produk, pergerakan stok, Buku Besar, dan mutasi Kas memakai TanStack Table: urut per kolom dan halaman.",
        "Kartu, panel, lencana, tombol, tabel, dan menu samping diselaraskan: datar, bayangan minimal, warna dari token terang/gelap.",
        "Warna lencana (Lunas, Menipis, Habis, dan lainnya) memakai kontras aman di kedua tema.",
      ] },
    ],
  },
  {
    version: "3.0.0", date: "2026-11-30", title: "Desain baru: navy, terang dulu (tahap 1)",
    groups: [
      { label: "Tampilan", items: [
        "Palet baru navy/biru dengan hijau emerald untuk angka positif. Mode terang menjadi bawaan; mode gelap tetap tersedia lewat tombol tema.",
        "Font Inter, jarak dan sudut seragam, bayangan dikurangi.",
        "Transisi halaman yang halus, kerangka pemuatan yang mirip isi halaman, dan layar error dengan tombol Coba lagi.",
      ] },
      { label: "Komponen", items: [
        "Fondasi komponen gaya shadcn/ui (tombol, kartu, lencana, input, dialog, menu, tabel) dengan Tailwind CSS.",
        "Grafik arus kas memakai Recharts dengan tooltip interaktif.",
        "Tabel Transaksi memakai TanStack Table: urut per kolom dan halaman.",
        "Halaman lain dimigrasikan bertahap; semua fitur dan data tetap sama.",
      ] },
    ],
  },
  {
    version: "2.5.0", date: "2026-11-29", title: "Perbaikan tampilan HP",
    groups: [
      { label: "Tampilan", items: [
        "Filter Transaksi di HP: kolom pencarian satu baris penuh, Dari dan Sampai berdampingan.",
        "Input tanggal terlihat jelas di iPhone (tinggi, format, dan ikon kalender).",
        "Tabel di HP: nama akun boleh turun baris sehingga kolom Debit/Kredit tidak terpotong.",
        "Respons sentuh pada tombol, chip, dan kartu daftar.",
      ] },
      { label: "Aplikasi (PWA)", items: ["Manifest ditambah launch_handler dan prefer_related_applications."] },
    ],
  },
  {
    version: "2.4.0", date: "2026-11-29", title: "Aplikasi terpasang yang selalu sinkron",
    groups: [
      { label: "Aplikasi (PWA & APK)", items: [
        "Pemberitahuan otomatis saat ada versi baru di web utama, dengan tombol Perbarui sekarang. Dicek saat aplikasi dibuka, saat kembali aktif, dan berkala.",
        "Banner status koneksi: aplikasi memberi tahu saat offline dan saat tersambung kembali.",
        "Tombol Pasang aplikasi (Android/Chrome) dan petunjuk untuk iPhone.",
        "Panel Aplikasi di Pengaturan: versi dan build terpasang, status sinkron dengan server, cek pembaruan manual.",
        "Aset statis yang sudah bernomor versi disimpan di perangkat agar aplikasi terbuka lebih cepat. Data keuangan dan halaman login tidak pernah disimpan di perangkat.",
        "APK menampilkan halaman cadangan dengan tombol Coba lagi bila koneksi gagal. Isi APK tetap dimuat dari web utama, sehingga selalu sama dengan web.",
      ] },
    ],
  },
  {
    version: "2.3.0", date: "2026-11-25", title: "Mode Makanan & Minuman",
    groups: [
      { label: "Produk & Persediaan", items: [
        "Pilihan jenis usaha: Umum atau Makanan & Minuman (hanya pemilik/admin yang dapat mengubah).",
        "Di mode F&B: saran takaran bahan per porsi untuk 11 menu umum (pecel lele, nasi goreng, ayam geprek, mie ayam, soto, bakso, sate, gado-gado, es teh, kopi susu, es jeruk), lengkap dengan penanda bahan pokok.",
        "Isi harga beli bahan untuk melihat biaya per porsi, margin, harga jual saran sesuai target margin, dan rencana kebutuhan bahan untuk sejumlah porsi.",
        "Resep tersimpan per produk. Takaran hanyalah perkiraan umum di lapangan, bukan resep resmi; selalu sesuaikan.",
      ] },
    ],
  },
  {
    version: "2.2.0", date: "2026-11-24", title: "Pintasan keyboard dan aksesibilitas",
    groups: [
      { label: "Kenyamanan", items: ["Pintasan keyboard: tekan ? untuk daftar; g lalu d/s/p/c/k/b/j/r/a untuk pindah halaman.", "Kolom pilihan (dropdown) dengan panah yang seragam, kotak centang dan tombol pilihan berwarna aksen."] },
      { label: "Aksesibilitas", items: ["Tautan “Lewati ke konten” untuk pengguna keyboard dan pembaca layar, serta warna teks bantu (placeholder) yang lebih terbaca."] },
    ],
  },
  {
    version: "2.1.0", date: "2026-11-23", title: "Pemulihan akun dan umpan balik",
    groups: [
      { label: "Keamanan", items: ["Halaman “Buat kata sandi baru” untuk tautan pemulihan di email; semua perangkat dikeluarkan setelah kata sandi diganti."] },
      { label: "Kenyamanan", items: ["Notifikasi singkat dengan animasi centang setelah mencatat transaksi, faktur, pembayaran, jurnal, stok, dan dokumen.", "Simulasi pembukuan interaktif di halaman awal; tombol Kembali di halaman masuk dan daftar."] },
    ],
  },
  {
    version: "2.0.0", date: "2026-11-21", title: "Lebih aman, lebih halus, lebih lengkap",
    groups: [
      { label: "Keamanan", items: [
        "Verifikasi dua langkah (TOTP) opsional, dan tombol “Keluar dari semua perangkat”.",
        "Keluar otomatis saat tidak aktif (bisa diatur: 15/30/60 menit atau nonaktif).",
        "Kata sandi baru minimal 10 karakter dengan huruf besar, kecil, dan angka.",
        "Header keamanan tambahan (HSTS, Permissions-Policy, CSP dasar, COOP/CORP) dan respons API tanpa cache.",
        "Log Aktivitas untuk pemilik/admin: riwayat perubahan data.",
        "Penutupan periode terkunci di database; periode yang sudah ditutup tidak bisa diubah diam-diam.",
      ] },
      { label: "Akuntansi", items: [
        "Tutup Buku bulanan dan tahunan dengan jurnal penutup ke Laba Ditahan dan buka kembali yang berjejak.",
        "Setor modal dan penarikan pribadi (prive) di Kas & Bank.",
        "Buku besar dengan saldo berjalan, serta laporan arus kas.",
      ] },
      { label: "Tampilan & kenyamanan", items: [
        "Mode terang/gelap dengan satu tombol, dan pencarian global (/ atau Ctrl+K).",
        "Satu bilah atas untuk semua ukuran layar; pemberitahuan menutup saat digulir.",
        "Grafik tren mini di kartu dashboard, bar komposisi pendapatan, grafik arus kas yang lebih rapi.",
        "Animasi masuk halaman yang halus dan menghormati pengaturan “kurangi gerakan”.",
        "Cetak A4 dan struk thermal 80 mm / 58 mm untuk faktur.",
      ] },
      { label: "Integrasi", items: [
        "Cadangan dan simpan dokumen ke Google Drive; notifikasi push; dibungkus sebagai aplikasi Android (TWA).",
      ] },
    ],
  },
  {
    version: "1.0.0", date: "2026-11-01", title: "Rilis pertama",
    groups: [{ label: "Dasar", items: ["Pembukuan double-entry, faktur penjualan/pembelian, produk & stok, laporan keuangan, dan dokumen."] }],
  },
];
