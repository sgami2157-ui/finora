import "./globals.css";
import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import NavLoader from "@/components/NavLoader";
import PwaRegister from "@/components/PwaRegister";

const APP_NAME = process.env.NEXT_PUBLIC_APP_NAME ?? "FINORA";
const font = Inter({ subsets: ["latin"], display: "swap", variable: "--font-sans" });

export const metadata: Metadata = {
  title: `${APP_NAME} — Pembukuan untuk UMKM`,
  description: "Pembukuan, laporan keuangan, dan analisis bisnis dalam Rupiah untuk UMKM Indonesia.",
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icon-192.png", apple: "/apple-touch-icon.png" },
  appleWebApp: { capable: true, title: "FINORA", statusBarStyle: "black-translucent" },
};
// Terapkan tema tersimpan sebelum cat pertama (tanpa kedip). Bawaan: terang.
const THEME_INIT = `try{var t=localStorage.getItem("finora:theme");if(t!=="light"&&t!=="dark")t="light";document.documentElement.dataset.theme=t;var m=document.querySelectorAll('meta[name=theme-color]');for(var i=0;i<m.length;i++)m[i].setAttribute("content",t==="light"?"#f8fafc":"#0b1220")}catch(e){document.documentElement.dataset.theme="light"}`;

export const viewport: Viewport = { themeColor: "#f8fafc", width: "device-width", initialScale: 1, viewportFit: "cover" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="id" className={font.variable} suppressHydrationWarning>
      <head><script dangerouslySetInnerHTML={{ __html: THEME_INIT }} /></head>
      <body>{children}<NavLoader /><PwaRegister /></body>
    </html>
  );
}
