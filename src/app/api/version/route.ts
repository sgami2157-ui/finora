import { NextResponse } from "next/server";
import { APP_VERSION } from "@/lib/changelog";

// Versi dan build yang sedang berjalan di server. Dipakai aplikasi terpasang (PWA/APK) untuk tahu bahwa ada versi baru.
// Tidak memuat data pengguna, jadi boleh diakses tanpa login.
export const dynamic = "force-dynamic";
export function GET() {
  const build = (process.env.VERCEL_GIT_COMMIT_SHA ?? "dev").slice(0, 7);
  return NextResponse.json({ version: APP_VERSION, build }, { headers: { "cache-control": "no-store" } });
}
