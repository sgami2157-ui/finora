"use client";
import { useCallback, useEffect, useState } from "react";
import { APP_VERSION } from "@/lib/changelog";
import { fetchServerVersion, isOutdated } from "@/lib/app-sync";

const LOCAL = { version: APP_VERSION, build: process.env.NEXT_PUBLIC_BUILD_ID ?? "dev" };
const EVERY_MS = 5 * 60 * 1000;

/** Mengawasi koneksi dan versi: memberi tahu saat offline dan saat ada versi baru di web utama. */
export default function AppSync() {
  const [online, setOnline] = useState(true);
  const [back, setBack] = useState(false);
  const [stale, setStale] = useState(false);

  const check = useCallback(async () => {
    if (!navigator.onLine) return;
    registrationUpdate();
    setStale(isOutdated(LOCAL, await fetchServerVersion()));
  }, []);

  useEffect(() => {
    setOnline(navigator.onLine);
    const on = () => { setOnline(true); setBack(true); setTimeout(() => setBack(false), 3500); check(); };
    const off = () => setOnline(false);
    const vis = () => { if (document.visibilityState === "visible") check(); };
    window.addEventListener("online", on); window.addEventListener("offline", off); document.addEventListener("visibilitychange", vis);
    const t = setInterval(check, EVERY_MS);
    check();
    return () => { window.removeEventListener("online", on); window.removeEventListener("offline", off); document.removeEventListener("visibilitychange", vis); clearInterval(t); };
  }, [check]);

  const refresh = async () => {
    try {
      const reg = await navigator.serviceWorker?.getRegistration();
      reg?.waiting?.postMessage({ type: "SKIP_WAITING" });
    } catch { /* abaikan */ }
    window.location.reload();
  };

  if (!online) return <div className="sync-bar warn" role="status">Anda sedang offline. Data tidak dapat disimpan sampai koneksi kembali.</div>;
  if (stale) return (
    <div className="sync-bar info" role="status">
      <span>Versi baru FINORA tersedia.</span>
      <button type="button" onClick={refresh}>Perbarui sekarang</button>
    </div>
  );
  if (back) return <div className="sync-bar ok" role="status">Tersambung kembali.</div>;
  return null;
}

function registrationUpdate() {
  try { navigator.serviceWorker?.getRegistration().then((r) => r?.update().catch(() => {})); } catch { /* abaikan */ }
}
