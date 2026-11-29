"use client";
import { useEffect, useState } from "react";
import { APP_VERSION } from "@/lib/changelog";
import { fetchServerVersion, isOutdated, type ServerVersion } from "@/lib/app-sync";
import { toast } from "@/lib/toast";

type BIPEvent = Event & { prompt: () => Promise<void>; userChoice: Promise<{ outcome: string }> };
const BUILD = process.env.NEXT_PUBLIC_BUILD_ID ?? "dev";

/** Info aplikasi terpasang: versi, status sinkron dengan server, cek pembaruan, dan pasang ke layar utama. */
export default function AppInfoPanel() {
  const [server, setServer] = useState<ServerVersion | null | undefined>(undefined);
  const [busy, setBusy] = useState(false);
  const [bip, setBip] = useState<BIPEvent | null>(null);
  const [standalone, setStandalone] = useState(false);
  const [ios, setIos] = useState(false);

  useEffect(() => {
    setStandalone(window.matchMedia("(display-mode: standalone)").matches || (navigator as unknown as { standalone?: boolean }).standalone === true);
    setIos(/iphone|ipad|ipod/i.test(navigator.userAgent));
    const h = (e: Event) => { e.preventDefault(); setBip(e as BIPEvent); };
    window.addEventListener("beforeinstallprompt", h);
    window.addEventListener("appinstalled", () => { setBip(null); setStandalone(true); });
    fetchServerVersion().then(setServer);
    return () => window.removeEventListener("beforeinstallprompt", h);
  }, []);

  const recheck = async () => {
    setBusy(true);
    try { const reg = await navigator.serviceWorker?.getRegistration(); await reg?.update(); } catch { /* abaikan */ }
    const s = await fetchServerVersion();
    setServer(s); setBusy(false);
    if (!s) toast("Tidak dapat menghubungi server.", "err");
    else if (isOutdated({ version: APP_VERSION, build: BUILD }, s)) toast("Ada versi baru. Muat ulang untuk memperbarui.");
    else toast("Aplikasi sudah versi terbaru.");
  };
  const install = async () => { if (!bip) return; await bip.prompt(); await bip.userChoice; setBip(null); };

  const status = server === undefined ? "Memeriksa…" : server === null ? "Tidak terhubung ke server" : isOutdated({ version: APP_VERSION, build: BUILD }, server) ? `Ada versi baru (${server.version})` : "Sinkron dengan web utama";

  return (
    <div className="form">
      <ul className="rows">
        <li className="row-card"><div className="row-main"><div><strong>Versi terpasang</strong><small className="sub">{APP_VERSION} · build {BUILD}</small></div></div></li>
        <li className="row-card"><div className="row-main"><div><strong>Status</strong><small className="sub">{status}</small></div></div></li>
        <li className="row-card"><div className="row-main"><div><strong>Mode</strong><small className="sub">{standalone ? "Terpasang sebagai aplikasi" : "Dibuka di browser"}</small></div></div></li>
      </ul>
      <div className="page-actions">
        <button className="btn" type="button" onClick={recheck} disabled={busy}>{busy ? "Memeriksa…" : "Cek pembaruan"}</button>
        {server && isOutdated({ version: APP_VERSION, build: BUILD }, server) && <button className="btn primary" type="button" onClick={() => window.location.reload()}>Muat ulang</button>}
        {!standalone && bip && <button className="btn primary" type="button" onClick={install}>Pasang aplikasi</button>}
      </div>
      {!standalone && !bip && ios && <p className="muted sm">iPhone/iPad: buka di Safari, ketuk Bagikan, lalu pilih Tambahkan ke Layar Utama.</p>}
      <p className="muted sm">Aplikasi selalu memuat isi dari web utama, jadi data dan fitur sama di semua perangkat. Data keuangan tidak disimpan di perangkat.</p>
    </div>
  );
}
