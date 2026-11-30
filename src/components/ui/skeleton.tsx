import { cn } from "@/lib/utils";

/** Placeholder pemuatan. Kilau halus; mati otomatis bila perangkat memilih kurangi gerakan. */
export function Skeleton({ className, ...p }: React.HTMLAttributes<HTMLDivElement>) {
  return (
    <div aria-hidden className={cn("relative overflow-hidden rounded-lg bg-surface2 before:absolute before:inset-0 before:-translate-x-full before:animate-shimmer before:bg-gradient-to-r before:from-transparent before:via-ink/5 before:to-transparent motion-reduce:before:animate-none", className)} {...p} />
  );
}
