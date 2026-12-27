import { RichTable } from "@/components/ui/rich-table";
import { supabaseServer } from "@/lib/supabase/server";
import { getBusiness, getCashAccounts, getBalances, idr } from "@/lib/data";
import { toCents } from "@/lib/accounting/money";
import { fmtDate } from "@/lib/format";
import { ProductActions, ProductRowActions, StockRequests, WasteRequests, WASTE_REASONS } from "@/components/ProductForms";
import { Badge, Callout, Empty, Kpi, PageHead, Panel, Term } from "@/components/ui";
import BusinessTypeSwitch, { type BusinessType } from "@/components/BusinessTypeSwitch";
import RecipePanel, { type SavedRow } from "@/components/RecipePanel";

type P = { id: string; name: string; sku: string | null; sell_price: number | string; stock_qty: number | string; stock_value: number | string; min_stock: number | string };
type M = { id: string; product_id: string | null; movement: string; qty: number | string; total_cost: number | string; moved_on: string };

const qtyFmt = (n: number) => n.toLocaleString("id-ID", { maximumFractionDigits: 4 });
const MOV: Record<string, { label: string; tone: "pos" | "neg" | "warn" }> = {
  in: { label: "Masuk", tone: "pos" }, out: { label: "Terjual", tone: "neg" }, adjustment: { label: "Penyesuaian", tone: "warn" },
};

export default async function ProductsPage() {
  const biz = await getBusiness();
  if (!biz) return (<><PageHead title="Produk & Persediaan" /><Empty icon="inbox" title="Buat bisnis terlebih dahulu"><a className="btn primary" href="/dashboard">Ke Dashboard</a></Empty></>);

  const sb = await supabaseServer();
  const [cash, pRes, mRes, bal, setRes, ingRes, recRes, reqRes, userRes, wasteRes, wreqRes] = await Promise.all([
    getCashAccounts(biz.id),
    sb.from("products").select("id,name,sku,sell_price,stock_qty,stock_value,min_stock").eq("business_id", biz.id).is("deleted_at", null).order("name").limit(500),
    sb.from("inventory_movements").select("id,product_id,movement,qty,total_cost,moved_on").eq("business_id", biz.id).not("product_id", "is", null).order("moved_on", { ascending: false }).order("created_at", { ascending: false }).limit(15),
    getBalances(biz.id, null, null),
    sb.from("business_settings").select("business_type").eq("business_id", biz.id).maybeSingle(),
    sb.from("ingredients").select("id,name,unit,ref_price").eq("business_id", biz.id).is("deleted_at", null).limit(1000),
    sb.from("recipe_items").select("product_id,ingredient_id,qty").eq("business_id", biz.id).limit(5000),
    sb.from("stock_adjustment_requests").select("id,product_id,counted_qty,count_date,reason").eq("business_id", biz.id).eq("status", "pending").order("created_at", { ascending: true }).limit(50),
    sb.auth.getUser(),
    sb.from("waste_logs").select("id,product_id,qty,total_cost,reason,waste_date").eq("business_id", biz.id).order("waste_date", { ascending: false }).order("created_at", { ascending: false }).limit(200),
    sb.from("waste_requests").select("id,product_id,qty,reason,note,waste_date").eq("business_id", biz.id).eq("status", "pending").order("created_at", { ascending: true }).limit(50),
  ]);
  const bizType: BusinessType = (setRes.data as { business_type?: string } | null)?.business_type === "fnb" ? "fnb" : "umum";
  const ingById = new Map(((ingRes.data ?? []) as { id: string; name: string; unit: string; ref_price: number | string | null }[]).map((i) => [i.id, i]));
  const saved: Record<string, SavedRow[]> = {};
  for (const r of (recRes.data ?? []) as { product_id: string; ingredient_id: string; qty: number | string }[]) {
    const ing = ingById.get(r.ingredient_id); if (!ing) continue;
    (saved[r.product_id] ??= []).push({ name: ing.name, unit: ing.unit as SavedRow["unit"], qty: Number(r.qty), price: ing.ref_price == null ? null : Number(ing.ref_price) });
  }
  const products = ((pRes.data ?? []) as P[]).map((p) => ({
    id: p.id, name: p.name, sku: p.sku, sell_price: Number(p.sell_price), stock_qty: Number(p.stock_qty), stock_value: Number(p.stock_value), min_stock: Number(p.min_stock),
  }));
  const moves = (mRes.data ?? []) as M[];
  const nameOf = new Map(products.map((p) => [p.id, p.name]));
  const uid = userRes.data.user?.id;
  const { data: memRow } = uid ? await sb.from("business_members").select("role").eq("business_id", biz.id).eq("user_id", uid).maybeSingle() : { data: null };
  const myRole = (memRow as { role?: string } | null)?.role ?? "viewer";
  const canPost = ["owner", "admin", "accountant"].includes(myRole);
  const qtyOf = new Map(products.map((p) => [p.id, p.stock_qty]));
  const stockReqs = ((reqRes.data ?? []) as { id: string; product_id: string; counted_qty: number | string; count_date: string; reason: string | null }[]).map((r) => ({
    id: r.id, product_name: nameOf.get(r.product_id) ?? "Produk", counted_qty: Number(r.counted_qty), current_qty: qtyOf.get(r.product_id) ?? 0, count_date: r.count_date, reason: r.reason,
  }));

  const wasteReqs = ((wreqRes.data ?? []) as { id: string; product_id: string; qty: number | string; reason: string; note: string | null; waste_date: string }[]).map((r) => ({
    id: r.id, product_name: nameOf.get(r.product_id) ?? "Produk", qty: Number(r.qty), current_qty: qtyOf.get(r.product_id) ?? 0, reason: r.reason, waste_date: r.waste_date, note: r.note,
  }));
  const wasteRows = (wasteRes.data ?? []) as { id: string; product_id: string; qty: number | string; total_cost: number | string; reason: string; waste_date: string }[];
  const wasteLabel = new Map(WASTE_REASONS.map((r) => [r.value, r.label]));
  const monthStart = new Date(Date.now() + 7 * 3600_000).toISOString().slice(0, 8) + "01";
  const wasteMonth = wasteRows.filter((w) => w.waste_date >= monthStart);
  const wasteMonthCents = wasteMonth.reduce((s, w) => s + toCents(Number(w.total_cost)), 0);
  const wasteByReason = new Map<string, number>();
  for (const w of wasteMonth) wasteByReason.set(w.reason, (wasteByReason.get(w.reason) ?? 0) + toCents(Number(w.total_cost)));

  const stockValue = products.reduce((s, p) => s + toCents(p.stock_value), 0);
  const empty = products.filter((p) => p.stock_qty <= 0).length;
  const low = products.filter((p) => p.stock_qty > 0 && p.min_stock > 0 && p.stock_qty <= p.min_stock).length;
  const glInv = bal.find((r) => r.code === "1-1400")?.cents ?? 0;
  const gap = glInv - stockValue;

  return (
    <>
      <PageHead title="Produk & Persediaan" desc={bizType === "fnb" ? "Menu, stok, dan resep. Sistem memberi saran takaran bahan yang lazim dipakai di lapangan." : "Daftar barang dagangan, jumlah stok, dan modalnya. Saat barang terjual, modalnya (HPP) dicatat otomatis."}>
        <BusinessTypeSwitch businessId={biz.id} value={bizType} />
      </PageHead>
      {bizType === "umum" && products.length === 0 && (
        <Callout title="Usaha makanan atau minuman?">Pilih <strong>Makanan &amp; Minuman</strong> di kanan atas. Anda akan mendapat saran takaran bahan per porsi (misalnya untuk pecel lele, nasi goreng, es teh), perhitungan biaya per porsi, dan rencana belanja bahan.</Callout>
      )}
      <div className="kpis">
        <Kpi label="Jumlah produk" value={String(products.length)} icon="box" tone="pri" hint={empty > 0 ? `${empty} produk stoknya habis` : "Semua punya stok"} />
        <Kpi label="Stok menipis" value={String(low)} icon="alert" tone={low > 0 ? "neg" : "pos"} hint={low > 0 ? "Sudah di bawah batas minimum" : "Tidak ada yang di bawah batas"} />
        <Kpi label="Nilai stok (modal)" value={idr(stockValue)} icon="coin" hint="Harga beli × jumlah stok" />
      </div>
      {Math.abs(gap) >= 1 && products.length > 0 && (
        <Callout tone="warn" title="Nilai stok berbeda dengan catatan keuangan">
          Catatan keuangan (Persediaan Barang) menunjukkan {idr(glInv)}, sedangkan nilai stok produk {idr(stockValue)}. Biasanya ini karena ada pembelian yang dicatat lewat menu Pembelian, bukan lewat “Tambah stok”. Untuk barang dagangan, gunakan “Tambah stok” di halaman ini.
        </Callout>
      )}
      {bizType === "fnb" && (
        <Panel title="Resep & takaran bahan" desc="Saran takaran per porsi untuk menu umum, hitung biaya per porsi, dan rencanakan belanja bahan">
          <RecipePanel key={products.map((p) => p.id).join(",")} businessId={biz.id} products={products.map((p) => ({ id: p.id, name: p.name, sell_price: p.sell_price }))} saved={saved} />
        </Panel>
      )}
      {(stockReqs.length > 0 || !canPost) && (
        <Panel title="Permintaan penyesuaian stok" desc="Hasil hitung dari staf menunggu persetujuan sebelum stok dan jurnal berubah">
          <StockRequests requests={stockReqs} canReview={canPost} />
        </Panel>
      )}
      {(wasteReqs.length > 0 || !canPost) && (
        <Panel title="Permintaan waste" desc="Waste yang diajukan staf menunggu persetujuan sebelum stok dan jurnal berubah">
          <WasteRequests requests={wasteReqs} canReview={canPost} />
        </Panel>
      )}
      {wasteRows.length > 0 && (
        <Panel title="Waste (barang terbuang)" desc="Biaya waste bulan ini tercatat di akun 6-1700 Beban Waste dan ikut Laporan Laba Rugi">
          <p className="sm"><strong>Bulan ini: {idr(wasteMonthCents)}</strong>{wasteByReason.size > 0 && <> · {[...wasteByReason.entries()].sort((a, b) => b[1] - a[1]).map(([r, c]) => `${wasteLabel.get(r) ?? r} ${idr(c)}`).join(" · ")}</>}</p>
          <RichTable
            columns={[{ id: "date", header: "Tanggal", sortable: true }, { id: "product", header: "Produk" }, { id: "reason", header: "Alasan" }, { id: "qty", header: "Jumlah", align: "right" }, { id: "value", header: "Nilai", align: "right" }]}
            rows={wasteRows.slice(0, 20).map((w) => ({
              id: w.id,
              cells: { date: <span className="whitespace-nowrap">{fmtDate(w.waste_date)}</span>, product: nameOf.get(w.product_id) ?? "(disembunyikan)", reason: <Badge tone="warn">{wasteLabel.get(w.reason) ?? w.reason}</Badge>, qty: qtyFmt(Number(w.qty)), value: idr(toCents(Number(w.total_cost))) },
              sort: { date: w.waste_date },
            }))}
          />
        </Panel>
      )}
      <div className="split">
        <Panel title="Kelola stok"><ProductActions businessId={biz.id} products={products} cashAccounts={cash.map((c) => ({ id: c.id, name: c.name, kind: c.kind }))} canPostAdjustment={canPost} /></Panel>
        <div className="stack">
          <Panel title="Daftar produk">
            {products.length === 0 ? (
              <Empty icon="box" title="Belum ada produk" desc="Tambahkan produk pertama Anda di panel kiri, lalu isi stoknya." />
            ) : (
              <RichTable
                columns={[
                  { id: "name", header: "Produk", sortable: true, title: true },
                  { id: "stock", label: "Stok", header: <Term tip="Jumlah barang yang tersedia. Atur Stok minimum lewat tombol Ubah; Anda diberi tanda saat stok menipis.">Stok</Term>, align: "right", sortable: true },
                  { id: "unit", label: "Modal/unit", header: <Term tip="Rata-rata harga beli per barang. Dipakai menghitung modal saat barang terjual.">Modal/unit</Term>, align: "right", sortable: true },
                  { id: "price", header: "Harga jual", align: "right", sortable: true },
                  { id: "margin", label: "Margin", header: <Term tip="Keuntungan per barang dibanding harga jualnya. Contoh: modal 10.000, jual 15.000 → margin 33%.">Margin</Term>, align: "right", sortable: true },
                  { id: "act", header: <span className="sr-only">Aksi</span> },
                ]}
                rows={products.map((p) => {
                  const unit = p.stock_qty > 0 ? p.stock_value / p.stock_qty : 0;
                  const margin = p.sell_price > 0 && unit > 0 ? Math.round(((p.sell_price - unit) / p.sell_price) * 100) : null;
                  return {
                    id: p.id,
                    cells: {
                      name: <div className="grid gap-0.5"><strong>{p.name}</strong>{p.sku && <small className="sub">{p.sku}</small>}</div>,
                      stock: <div className="grid justify-items-end gap-0.5"><span>{p.stock_qty <= 0 ? <Badge tone="neg">Habis</Badge> : <>{qtyFmt(p.stock_qty)}{p.min_stock > 0 && p.stock_qty <= p.min_stock && <> <Badge tone="warn">Menipis</Badge></>}</>}</span>{p.min_stock > 0 && <small className="sub">Min. {qtyFmt(p.min_stock)}</small>}</div>,
                      unit: unit > 0 ? idr(toCents(unit)) : "–", price: idr(toCents(p.sell_price)),
                      margin: margin == null ? "–" : <Badge tone={margin >= 20 ? "pos" : margin >= 0 ? "warn" : "neg"}>{margin}%</Badge>,
                      act: <ProductRowActions id={p.id} name={p.name} price={p.sell_price} minStock={p.min_stock} />,
                    },
                    sort: { name: p.name, stock: p.stock_qty, unit, price: p.sell_price, margin: margin ?? -1000 },
                  };
                })}
              />
            )}
          </Panel>
          <Panel title="Pergerakan stok terbaru">
            {moves.length === 0 ? <p className="muted sm">Belum ada pergerakan stok.</p> : (
              <RichTable
                columns={[
                  { id: "date", header: "Tanggal", sortable: true }, { id: "product", header: "Produk" }, { id: "kind", header: "Jenis" },
                  { id: "qty", header: "Jumlah", align: "right" }, { id: "value", header: "Nilai", align: "right" },
                ]}
                rows={moves.map((m) => {
                  const t = MOV[m.movement] ?? { label: m.movement, tone: "warn" as const };
                  return {
                    id: m.id,
                    cells: {
                      date: <span className="whitespace-nowrap">{fmtDate(m.moved_on)}</span>, product: m.product_id ? nameOf.get(m.product_id) ?? "(disembunyikan)" : "–",
                      kind: <Badge tone={t.tone}>{t.label}</Badge>, qty: qtyFmt(Number(m.qty)), value: idr(toCents(Number(m.total_cost))),
                    },
                    sort: { date: m.moved_on },
                  };
                })}
              />
            )}
          </Panel>
        </div>
      </div>
    </>
  );
}
