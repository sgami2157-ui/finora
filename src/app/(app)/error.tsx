"use client";
import { useEffect } from "react";
import { AlertTriangle, RotateCw } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";

/** Batas error halaman: pesan yang jelas dan tombol coba lagi. Detail teknis tidak ditampilkan ke pengguna. */
export default function Error({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => { console.error(error); }, [error]);
  return (
    <Card className="mx-auto mt-10 grid max-w-md justify-items-center gap-3 p-8 text-center" role="alert">
      <span className="grid size-12 place-items-center rounded-full bg-danger/10 text-danger"><AlertTriangle className="size-6" aria-hidden /></span>
      <h2 className="text-lg font-semibold">Halaman tidak dapat dimuat</h2>
      <p className="text-sm text-subtle">Terjadi gangguan saat mengambil data. Data Anda aman. Coba lagi, dan bila masih gagal, muat ulang aplikasi.</p>
      {error.digest && <p className="font-mono text-xs text-subtle">Kode: {error.digest}</p>}
      <Button onClick={reset}><RotateCw /> Coba lagi</Button>
    </Card>
  );
}
