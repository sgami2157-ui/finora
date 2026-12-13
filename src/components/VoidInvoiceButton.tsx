"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { supabaseBrowser } from "@/lib/supabase/client";
import { friendlyError } from "@/lib/friendly";
import { toast } from "@/lib/toast";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";

/** Batalkan faktur: membalik jurnal faktur, pembayaran, dan HPP, mengembalikan stok, lalu menandai faktur batal (satu transaksi database). */
export default function VoidInvoiceButton({ invoiceId, number, back, hasStock }: { invoiceId: string; number: string; back: string; hasStock: boolean }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function run() {
    setBusy(true); setErr(null);
    const { error } = await supabaseBrowser().rpc("void_invoice", { p_invoice: invoiceId, p_reason: reason.trim(), p_date: null });
    setBusy(false);
    if (error) { setErr(friendlyError(error.message)); return; }
    toast(`Faktur ${number} dibatalkan.`);
    setOpen(false);
    router.push(back);
    router.refresh();
  }
  return (
    <>
      <Button variant="destructive" size="sm" onClick={() => { setReason(""); setErr(null); setOpen(true); }}>Batalkan faktur</Button>
      <Dialog open={open} onOpenChange={(o) => !busy && setOpen(o)}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>Batalkan faktur {number}?</DialogTitle>
            <DialogDescription>
              Semua catatan terkait ikut dibalik sekaligus: jurnal faktur, pembayaran{hasStock ? ", HPP, dan stok dikembalikan" : ""}. Data asli tidak dihapus dan tetap terlihat di Jurnal sebagai pasangan jurnal pembalik.
            </DialogDescription>
          </DialogHeader>
          <label className="field"><span>Alasan pembatalan (wajib)</span>
            <textarea rows={2} maxLength={200} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Mis. salah input nominal" />
          </label>
          {err && <div className="alert err" role="alert">{err}</div>}
          <DialogFooter>
            <Button variant="secondary" onClick={() => setOpen(false)} disabled={busy}>Kembali</Button>
            <Button variant="destructive" onClick={run} disabled={busy || reason.trim().length < 3}>{busy ? "Membatalkan…" : "Ya, batalkan"}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
