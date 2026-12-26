# FINORA — Akuntansi double-entry untuk UMKM

Aplikasi web berbahasa Indonesia (IDR, zona waktu Asia/Jakarta) untuk pembukuan UMKM. Next.js 15 (App Router, React 19, TypeScript strict) + Supabase (Auth, Postgres, RLS) + Vercel. Produksi: https://finora-appfuture.vercel.app

Versi saat ini: lihat `package.json` dan `CHANGELOG.md` (3.6.2 di produksi; perubahan Phase 0 berstatus "Belum dirilis").

## Yang ada (ringkas; rincian dan status verifikasi di `docs/ROADMAP.md`)
Jurnal double-entry (draft → posted → reversed, tidak dapat diubah setelah posted), kas & bank, penjualan (banyak produk, HPP otomatis), pembelian, biaya, piutang/utang, pembayaran, persediaan dengan HPP rata-rata tertimbang, resep F&B (hanya perhitungan biaya), laporan (laba rugi, neraca, neraca saldo, arus kas, buku besar) dengan filter harian/bulanan/rentang, penutupan bulan/tahun dan kunci periode, setoran modal/prive, rekonsiliasi bank (impor CSV), Batalkan faktur, log audit, 2FA TOTP opsional, backup ke Google Drive (belum diverifikasi dengan akun nyata), PWA dan pembungkus Android.

Belum ada: stok bahan baku dan deduksi berbasis resep, waste, konsumsi karyawan, kasbon, rekonsiliasi laci kas, opname terstruktur, retur, pajak, FIFO, UI manajemen peran, tes end-to-end. Lihat `docs/ROADMAP.md`.

## Menjalankan lokal
Butuh Node.js >= 22.6 untuk `npm test` (type-stripping bawaan Node); aplikasi sendiri mensyaratkan Node >= 20.
```bash
npm install                  # buat dan commit package-lock.json bila belum ada (lihat docs/TESTING.md)
cp .env.example .env.local   # isi nilai Supabase; JANGAN commit
npm test                     # 47 tes logika murni
npm run typecheck && npm run lint && npm run build
npm run dev
```
Tes database (butuh Postgres 16 lokal, TIDAK PERNAH untuk produksi): `npm run test:db` — lihat `docs/TESTING.md`.

## Dokumentasi
| Dokumen | Isi |
|---|---|
| `docs/ARCHITECTURE.md` | Arsitektur dan aturan integritas yang benar-benar ditegakkan |
| `docs/DATABASE.md` | Migrasi, urutan, bootstrap, staging, produksi, pemulihan, baseline skema |
| `docs/TESTING.md` | Tes aplikasi, tes SQL, CI, regresi akuntansi |
| `docs/SECURITY.md` | Tinjauan keamanan, matriks peran, langkah manual dashboard |
| `docs/DEPLOYMENT.md` | Variabel lingkungan dan deploy |
| `docs/ROADMAP.md` | Status fitur sebenarnya dan rencana |
| `docs/DESIGN_SYSTEM.md`, `docs/GOOGLE_DRIVE.md`, `docs/ANDROID.md`, `docs/MACALY.md` | Topik khusus |
| `supabase/data-fixes/README.md` | Koreksi data produksi yang sudah diterapkan (bukan migrasi) |

## Aturan penting
- Jurnal posted permanen; koreksi lewat pembalikan atau Batalkan faktur.
- Semua operasi uang lewat RPC database atomik; klien tidak menulis tabel keuangan langsung (dijaga trigger).
- Jangan commit `.env*`, kunci service-role, atau rahasia lain.
- Koreksi data tidak boleh ditaruh di `supabase/migrations/` (lihat `docs/DATABASE.md`).
