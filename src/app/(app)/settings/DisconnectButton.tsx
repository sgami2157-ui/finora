"use client";
import { useRouter } from "next/navigation";
import { useConfirm } from "@/components/ui/confirm-dialog";
import { toast } from "@/lib/toast";

export default function DisconnectButton({ businessId }: { businessId: string }) {
  const router = useRouter();
  const [ask, dialog] = useConfirm();
  async function run() {
    if (!(await ask({ title: "Putuskan Google Drive?", description: "File yang sudah ada di Drive tidak dihapus.", confirmLabel: "Putuskan", destructive: true }))) return;
    const res = await fetch("/api/google/disconnect", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ business: businessId }) });
    if (!res.ok) toast("Gagal memutuskan koneksi.", "err"); else { toast("Google Drive diputuskan."); router.refresh(); }
  }
  return <><button onClick={run}>Putuskan koneksi</button>{dialog}</>;
}
