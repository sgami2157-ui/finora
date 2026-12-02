import { RichTable } from "@/components/ui/rich-table";
import { supabaseServer } from "@/lib/supabase/server";
import { getBusiness, getCashAccounts, idr } from "@/lib/data";
import { toCents } from "@/lib/accounting/money";
import { fmtDate } from "@/lib/format";
import { Badge, Empty, Kpi, PageHead, Panel } from "@/components/ui";
import { AutoMatchButton, CompletePanel, ImportPanel, StatementTable, type CounterAcc, type OpenBook, type StmtLine } from "@/components/BankRecon";

export const metadata = { title: "Rekonsiliasi Bank" };

export default async function BankReconPage({ searchParams }: { searchParams: Promise<{ rek?: string }> }) {
  const { rek } = await searchParams;
  const biz = await getBusiness();
  if (!biz) return (<><PageHead title="Rekonsiliasi Bank" /><Empty icon="inbox" title="Buat bisnis terlebih dahulu"><a className="btn primary" href="/dashboard">Ke Dashboard</a></Empty></>);
  const accounts = await getCashAccounts(biz.id);
  const banks = accounts.filter((a) => a.kind === "bank");
  const list = banks.length ? banks : accounts;
  if (list.length === 0) return (<><PageHead title="Rekonsiliasi Bank" desc="Cocokkan catatan Anda dengan rekening koran bank." /><Empty icon="bank" title="Belum ada rekening" desc="Tambahkan rekening bank di Kas & Bank dahulu."><a className="btn primary" href="/cash">Ke Kas & Bank</a></Empty></>);
  const acc = list.find((a) => a.id === rek) ?? list[0];

  const sb = await supabaseServer();
  const [{ data: stmt }, { data: open }, { data: hist }, { data: counters }] = await Promise.all([
    sb.from("bank_statement_lines").select("id,line_date,description,reference,amount,matched_line_id,reconciliation_id").eq("business_id", biz.id).eq("cash_account_id", acc.id).is("reconciliation_id", null).order("line_date").order("created_at").limit(1000),
    sb.rpc("bank_ledger_open", { p_business: biz.id, p_cash: acc.id, p_to: null }),
    sb.from("bank_reconciliations").select("id,statement_date,statement_balance,difference,notes,completed_at").eq("business_id", biz.id).eq("cash_account_id", acc.id).order("statement_date", { ascending: false }).limit(12),
    sb.from("accounts").select("id,code,name").eq("business_id", biz.id).eq("is_active", true).eq("is_cash", false).order("code").limit(300),
  ]);

  // Label jurnal untuk mutasi yang sudah cocok.
  const matchedIds = (stmt ?? []).map((s) => s.matched_line_id).filter((x): x is string => !!x);
  const label = new Map<string, string>();
  if (matchedIds.length) {
    const { data: jl } = await sb.from("journal_lines").select("id,entry_id").in("id", matchedIds);
    const eids = Array.from(new Set((jl ?? []).map((l) => l.entry_id)));
    const { data: en } = eids.length ? await sb.from("journal_entries").select("id,number").in("id", eids) : { data: [] as { id: string; number: string }[] };
    const num = new Map((en ?? []).map((e) => [e.id, e.number]));
    for (const l of jl ?? []) label.set(l.id, num.get(String(l.entry_id)) ?? "jurnal");
  }
  const lines: StmtLine[] = (stmt ?? []).map((s) => ({ id: s.id, date: s.line_date, description: s.description, reference: s.reference, amount: Number(s.amount), matchedLabel: s.matched_line_id ? label.get(s.matched_line_id) ?? "jurnal" : null }));
  const ledger: OpenBook[] = ((open ?? []) as { line_id: string; number: string; entry_date: string; description: string | null; amount: number | string }[]).map((o) => ({ line_id: o.line_id, number: o.number, date: o.entry_date, description: o.description ?? "", amount: Number(o.amount) }));
  const counterAccs: CounterAcc[] = (counters ?? []).map((a) => ({ id: a.id, label: `${a.code} · ${a.name}` }));
  const unmatched = lines.filter((l) => !l.matchedLabel);
  const lastDate = hist?.[0]?.statement_date ?? null;
  const bookOnlyTotal = ledger.reduce((s, o) => s + toCents(o.amount), 0);

  return (
    <>
      <PageHead title="Rekonsiliasi Bank" desc="Cocokkan mutasi rekening koran dengan jurnal, jelaskan selisihnya, lalu kunci hasilnya." />
      {list.length > 1 && (
        <nav className="seg mb-3" aria-label="Pilih rekening">
          {list.map((a) => <a key={a.id} href={`/bank-reconciliation?rek=${a.id}`} className={a.id === acc.id ? "on" : ""} aria-current={a.id === acc.id ? "page" : undefined}>{a.name}</a>)}
        </nav>
      )}
      <div className="kpis">
        <Kpi label="Saldo buku" value={idr(acc.balance)} icon="bank" tone="pri" hint={acc.name} />
        <Kpi label="Mutasi belum dicocokkan" value={String(unmatched.length)} icon="clipcheck" hint={`${lines.length - unmatched.length} sudah cocok, menunggu diselesaikan`} />
        <Kpi label="Di buku, belum di bank" value={String(ledger.length)} icon="book" hint={ledger.length ? `Bersih ${idr(bookOnlyTotal)}` : "Semua transaksi buku sudah cocok"} />
      </div>
      <div className="split">
        <div className="stack">
          <Panel title="Mutasi rekening koran" desc="Yang belum masuk rekonsiliasi selesai" action={<AutoMatchButton businessId={biz.id} cashId={acc.id} disabled={unmatched.length === 0} />}>
            {lines.length === 0 ? <Empty icon="inbox" title="Belum ada mutasi" desc="Impor CSV rekening koran di panel sebelah." /> : <StatementTable lines={lines} ledger={ledger} counters={counterAccs} />}
          </Panel>
          <Panel title="Ada di buku, belum tampil di bank" desc="Contoh: cek yang belum cair atau transfer yang masih berjalan. Cocokkan dari daftar mutasi bila mutasinya sudah masuk.">
            {ledger.length === 0 ? <Empty icon="clipcheck" title="Tidak ada" desc="Setiap transaksi pada rekening ini sudah dicocokkan dengan mutasi bank." /> : (
              <RichTable pageSize={10}
                columns={[{ id: "date", header: "Tanggal" }, { id: "desc", header: "Keterangan", title: true }, { id: "no", header: "Jurnal" }, { id: "amt", header: "Jumlah", align: "right" }]}
                rows={ledger.map((o) => ({ id: o.line_id, cells: { date: <span className="whitespace-nowrap">{fmtDate(o.date)}</span>, desc: o.description || o.number, no: o.number, amt: <Badge tone={o.amount >= 0 ? "pos" : "neg"}>{o.amount >= 0 ? "+" : "−"} {idr(Math.abs(toCents(o.amount)))}</Badge> } }))} />
            )}
          </Panel>
          <Panel title="Riwayat rekonsiliasi">
            {(hist ?? []).length === 0 ? <Empty icon="clipcheck" title="Belum ada rekonsiliasi selesai" /> : (
              <RichTable pageSize={12}
                columns={[{ id: "date", header: "Per tanggal" }, { id: "bal", header: "Saldo bank", align: "right" }, { id: "diff", header: "Selisih", align: "right" }, { id: "note", header: "Catatan", title: true }]}
                rows={(hist ?? []).map((h) => ({ id: h.id, cells: {
                  date: fmtDate(h.statement_date), bal: idr(toCents(Number(h.statement_balance))),
                  diff: Number(h.difference) === 0 ? <Badge tone="pos">Seimbang</Badge> : <Badge tone="warn">{idr(toCents(Number(h.difference)))}</Badge>,
                  note: h.notes ?? "–" } }))} />
            )}
          </Panel>
        </div>
        <div className="stack">
          <Panel title="Impor rekening koran"><ImportPanel businessId={biz.id} cashId={acc.id} /></Panel>
          <Panel title="Selesaikan rekonsiliasi" desc="Masukkan saldo akhir di rekening koran"><CompletePanel businessId={biz.id} cashId={acc.id} lastDate={lastDate} unmatched={unmatched.length} /></Panel>
        </div>
      </div>
    </>
  );
}
