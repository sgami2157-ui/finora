# Lingkungan dan deploy

## Variabel lingkungan (nama saja; nilai TIDAK boleh di repositori)
| Variabel | Lingkup | Fungsi |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `NEXT_PUBLIC_APP_NAME` | publik | Koneksi klien (anon key bukan rahasia; RLS yang melindungi) |
| `SUPABASE_SERVICE_ROLE_KEY` | **server** | Melewati RLS; hanya `src/lib/supabase/server.ts` dan cron |
| `CRON_SECRET` | **server** | Otorisasi `/api/cron/notify` (dipanggil Vercel Cron, `vercel.json`: harian 01:00 UTC) |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URI`, `TOKEN_ENCRYPTION_KEY` | server | OAuth Google Drive; token terenkripsi |
| `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` | server | Web push |
| `ANDROID_SHA`, `ANDROID_PACKAGE_NAME` | server | `/.well-known/assetlinks.json` |
| `NEXT_PUBLIC_BUILD_ID`, `VERCEL_GIT_COMMIT_SHA` | otomatis | Versi/build |
`MACALY_*` ada di `.env.example` tetapi integrasinya belum terverifikasi (`docs/MACALY.md`).

## Deploy (Vercel)
- Repo `sgami2157-ui/finora`, branch `main` → produksi otomatis pada setiap push. Branch lain → preview (memakai variabel Preview).
- Project Vercel `prj_rWMTnIAtVWaAJMQiUSzvDCdvpStn`; fungsi berjalan di `iad1` sementara database di ap-southeast-1 (latensi; pertimbangkan region `sin1`, belum dilakukan).
- `vercel.json`: `npm install` dan `npm run build`.
- Build Vercel menjalankan pengecekan tipe Next.js; `ignoreBuildErrors` tidak diaktifkan.
- **Jangan push ke `main` sebelum persetujuan**: push ke `main` = deploy produksi. Kerjakan di branch (preview) dan buka pull request.
- Migrasi database tidak otomatis mengikuti deploy; diterapkan terpisah (lihat `docs/DATABASE.md`). Urutan aman: migrasi kompatibel-mundur dulu, lalu deploy kode yang memakainya.

## Android
Lihat `docs/ANDROID.md` (workflow `Build Android APK` manual).
