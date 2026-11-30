/** Transisi halaman: memudar halus (hanya opacity, supaya elemen fixed di dalam halaman tidak terganggu). */
export default function PageTransition({ children }: { children: React.ReactNode }) {
  return <div className="animate-fade-in motion-reduce:animate-none">{children}</div>;
}
