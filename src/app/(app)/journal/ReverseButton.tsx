"use client";
import { friendlyError } from "@/lib/friendly";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { supabaseBrowser } from "@/lib/supabase/client";
import { useConfirm } from "@/components/ui/confirm-dialog";
import { toast } from "@/lib/toast";
import { todayJakarta } from "@/lib/format";

export default function ReverseButton({ id }: { id: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [ask, dialog] = useConfirm();
  async function run() {
    if (!(await ask({ title: "Balik jurnal ini?", description: "Jurnal pembalik akan dibuat; jurnal asli tidak dihapus.", confirmLabel: "Balik jurnal" }))) return;
    setBusy(true);
    const { error } = await supabaseBrowser().rpc("reverse_journal_entry", { p_entry: id, p_date: todayJakarta() });
    setBusy(false);
    if (error) toast(friendlyError(error.message), "err"); else { toast("Jurnal pembalik dibuat."); router.refresh(); }
  }
  return <><button onClick={run} aria-busy={busy} disabled={busy}>Balik</button>{dialog}</>;
}
