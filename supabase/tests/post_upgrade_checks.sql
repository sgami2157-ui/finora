-- Pemeriksaan integritas setelah migrasi (hanya-baca; AMAN di produksi). Setiap baris hasil harus 0 / true.
select 'jurnal_timpang' chk, count(*)::text v from (select e.id from journal_entries e join journal_lines l on l.entry_id = e.id where e.status in ('posted','reversed') group by e.id having sum(l.debit) <> sum(l.credit)) x
union all select 'jurnal_tanpa_baris', count(*)::text from journal_entries e where e.status in ('posted','reversed') and not exists (select 1 from journal_lines l where l.entry_id = e.id)
union all select 'draft_tertinggal', count(*)::text from journal_entries where status = 'draft'
union all select 'faktur_paid_ne_pembayaran', count(*)::text from invoices i where i.deleted_at is null and i.paid <> coalesce((select sum(p.amount) from payments p where p.invoice_id = i.id), 0)
union all select 'stok_negatif', count(*)::text from products where stock_qty < 0 or stock_value < 0
union all select 'stok_ne_pergerakan', count(*)::text from products p where p.deleted_at is null and (
  abs(p.stock_qty - coalesce((select sum(case m.movement when 'out' then -m.qty else m.qty end) from inventory_movements m where m.product_id = p.id), 0)) > 0.0001
  or abs(p.stock_value - coalesce((select sum(case m.movement when 'out' then -m.total_cost when 'in' then m.total_cost else case when m.qty < 0 then -m.total_cost else m.total_cost end end) from inventory_movements m where m.product_id = p.id), 0)) > 0.01)
union all select 'pergerakan_tanpa_jurnal', count(*)::text from inventory_movements where journal_entry_id is null
union all select 'debit_ne_kredit_total', (select (coalesce(sum(debit),0) <> coalesce(sum(credit),0))::text from journal_lines l join journal_entries e on e.id = l.entry_id where e.status in ('posted','reversed'));
