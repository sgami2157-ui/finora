import { Skeleton } from "@/components/ui/skeleton";
import { Card } from "@/components/ui/card";

/** Kerangka halaman umum: judul, deretan kartu KPI, dan satu panel tabel. Tata letak tidak melompat saat data tiba. */
export default function PageSkeleton() {
  return (
    <div aria-busy="true" aria-live="polite" className="grid gap-5">
      <span className="sr-only">Memuat halaman…</span>
      <div className="grid gap-2"><Skeleton className="h-8 w-56" /><Skeleton className="h-4 w-80 max-w-full" /></div>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        {[0, 1, 2, 3].map((i) => <Card key={i} className="grid gap-3 p-4"><Skeleton className="h-3 w-20" /><Skeleton className="h-7 w-28" /></Card>)}
      </div>
      <Card className="grid gap-3 p-5">
        <Skeleton className="h-5 w-40" />
        {[0, 1, 2, 3, 4].map((i) => <Skeleton key={i} className="h-10 w-full" />)}
      </Card>
    </div>
  );
}
