import type { ReactNode } from "react";
import Link from "next/link";
import { Icon, Logo } from "./Icon";

export default function AuthShell({ mode, children }: { mode: "login" | "register"; children: ReactNode }) {
  const reg = mode === "register";
  return (
    <div className="auth">
      <aside className="auth-brand">
        <Link href="/"><Logo size={40} /></Link>
        <div className="auth-msg">
          <h2>{reg ? "Mulai catat keuangan bisnis Anda dengan benar." : "Selamat datang kembali."}</h2>
          <ul>
            {["Pembukuan rapi tanpa perlu belajar akuntansi", "Laporan untung rugi otomatis", "Data usaha Anda aman dan terpisah"].map((t) => (
              <li key={t}><Icon name="check" size={20} className="pos" />{t}</li>
            ))}
          </ul>
        </div>
        <small>© 2026 FINORA</small>
      </aside>
      <section className="auth-form">
        <Link href="/" className="auth-back" aria-label="Kembali ke halaman utama"><span aria-hidden="true">←</span> Kembali</Link>
        <div className="auth-box">{children}</div>
      </section>
    </div>
  );
}
