-- Snapshot hanya-baca untuk uji kompatibilitas klon produksi (sebelum/sesudah 0023-0025). AMAN dijalankan di klon; tidak menulis apa pun.
-- Keluaran: baris 'kunci|nilai'. Dibandingkan sebelum vs sesudah oleh scripts/clone-compat.sh.
select 'n|' || t || '|' || c from (
  select 'journal_entries' t, count(*)::text c from journal_entries union all
  select 'journal_lines', count(*)::text from journal_lines union all
  select 'invoices', count(*)::text from invoices union all
  select 'invoices_void', count(*)::text from invoices where voided_at is not null union all
  select 'payments', count(*)::text from payments union all
  select 'products', count(*)::text from products union all
  select 'inventory_movements', count(*)::text from inventory_movements union all
  select 'audit_logs', count(*)::text from audit_logs union all
  select 'period_closings', count(*)::text from period_closings union all
  select 'business_members', count(*)::text from business_members union all
  select 'accounts', count(*)::text from accounts) x
union all select 'h|journal_entries|' || coalesce(md5(string_agg(e.id::text || e.status || e.entry_date || coalesce(e.reverses_id::text,''), ',' order by e.id)), '') from journal_entries e
union all select 'h|journal_lines|' || coalesce(md5(string_agg(l.id::text || l.account_id || l.debit || l.credit, ',' order by l.id)), '') from journal_lines l
union all select 'h|invoices|' || coalesce(md5(string_agg(i.id::text || i.total || i.paid || coalesce(i.voided_at::text,'-') || coalesce(i.journal_entry_id::text,''), ',' order by i.id)), '') from invoices i
union all select 'h|stock|' || coalesce(md5(string_agg(p.id::text || p.stock_qty || p.stock_value, ',' order by p.id)), '') from products p
union all select 'h|movements|' || coalesce(md5(string_agg(m.id::text || m.qty || m.total_cost || coalesce(m.journal_entry_id::text,'') || coalesce(m.invoice_id::text,''), ',' order by m.id)), '') from inventory_movements m
union all select 'h|audit_logs|' || coalesce(md5(string_agg(a.id::text, ',' order by a.id)), '') from audit_logs a
union all select 'h|members|' || coalesce(md5(string_agg(b.business_id::text || b.user_id || b.role, ',' order by b.business_id, b.user_id)), '') from business_members b
union all select 'h|locked_until|' || coalesce(md5(string_agg(s.business_id::text || coalesce(s.locked_until::text,'-'), ',' order by s.business_id)), '') from business_settings s
union all select 'h|period_closings|' || coalesce(md5(string_agg(c.id::text || c.action || coalesce(c.locked_until::text,'-'), ',' order by c.id)), '') from period_closings c
union all select 'sum|debit|' || coalesce(sum(debit),0) from journal_lines l join journal_entries e on e.id = l.entry_id where e.status in ('posted','reversed')
union all select 'sum|credit|' || coalesce(sum(credit),0) from journal_lines l join journal_entries e on e.id = l.entry_id where e.status in ('posted','reversed')
order by 1;
