"use client";
import * as React from "react";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";

export type ConfirmOptions = { title: string; description?: string; confirmLabel?: string; cancelLabel?: string; destructive?: boolean };

/**
 * Pengganti window.confirm: dialog yang bisa diakses (fokus terkunci, Esc menutup, tema terang/gelap).
 * Pemakaian: const [ask, dialog] = useConfirm(); if (!(await ask({ title: "..." }))) return; ... lalu render {dialog}.
 */
export function useConfirm() {
  const [state, setState] = React.useState<{ opts: ConfirmOptions; resolve: (v: boolean) => void } | null>(null);
  const ask = React.useCallback((opts: ConfirmOptions) => new Promise<boolean>((resolve) => setState({ opts, resolve })), []);
  const close = (v: boolean) => { state?.resolve(v); setState(null); };
  const o = state?.opts;
  const dialog = (
    <Dialog open={!!state} onOpenChange={(open) => { if (!open) close(false); }}>
      <DialogContent className="max-w-md">
        <DialogHeader>
          <DialogTitle>{o?.title}</DialogTitle>
          {o?.description && <DialogDescription>{o.description}</DialogDescription>}
        </DialogHeader>
        <DialogFooter>
          <Button variant="secondary" onClick={() => close(false)}>{o?.cancelLabel ?? "Batal"}</Button>
          <Button variant={o?.destructive ? "destructive" : "default"} onClick={() => close(true)} autoFocus>{o?.confirmLabel ?? "Lanjutkan"}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
  return [ask, dialog] as const;
}
