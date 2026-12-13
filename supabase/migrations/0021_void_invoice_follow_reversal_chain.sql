-- 0021: Batalkan faktur mengikuti rantai pembalikan.
-- Bug (13 Des 2026): jika jurnal faktur/pembayaran sudah pernah dibalik lalu dibalik lagi, jurnal yang aktif adalah jurnal pembalik terakhir
-- (bukan jurnal asli). Versi 0019 hanya membalik jurnal yang terhubung langsung dan berstatus posted, sehingga jurnal aktif itu terlewat
-- (INV-202612-025A8C: Kas +36.000 dan Penjualan 36.000 tertinggal setelah faktur dibatalkan).
-- Perbaikan: telusuri rantai reverses_id sampai ujung; balik ujung rantai jika posted dan kedalamannya genap (efek aktif).

-- Batalkan faktur: membalik jurnal faktur, pembayaran, dan HPP yang masih aktif, mengembalikan stok, dan menandai faktur dibatalkan.
-- Atomik (satu transaksi). Jurnal yang sudah dibalik sebelumnya dilewati. Pembelian yang stoknya sudah terpakai ditolak.
create or replace function void_invoice(p_invoice uuid, p_reason text, p_date date default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  inv invoices; rsn text := nullif(btrim(coalesce(p_reason, '')), ''); d date; eid uuid; est journal_status; rid uuid;
  ids uuid[]; cur uuid; nxt uuid; depth int; mv inventory_movements; pr products; n_rev int := 0; n_skip int := 0; n_stock int := 0;
begin
  select * into inv from invoices where id = p_invoice for update;
  if not found then raise exception 'Faktur tidak ditemukan'; end if;
  if not is_member(inv.business_id, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat membatalkan faktur';
  end if;
  if inv.deleted_at is not null then raise exception 'Faktur sudah dibatalkan'; end if;
  if rsn is null or length(rsn) < 3 then raise exception 'Alasan pembatalan wajib diisi (minimal 3 karakter)'; end if;
  if length(rsn) > 200 then rsn := left(rsn, 200); end if;
  d := coalesce(p_date, jakarta_today());
  perform set_config('finora.fin_write', '1', true);
  perform set_config('finora.stock_write', '1', true);
  perform set_config('finora.void_write', '1', true);

  select array_agg(distinct x.eid) into ids from (
    select p.journal_entry_id eid from payments p where p.invoice_id = inv.id and p.journal_entry_id is not null
    union all select m.journal_entry_id from inventory_movements m where m.invoice_id = inv.id and m.journal_entry_id is not null
    union all select inv.journal_entry_id where inv.journal_entry_id is not null) x;

  -- Ikuti rantai pembalikan sampai jurnal terakhir. Kedalaman genap (0 = asli, 2, 4, ...) berarti efeknya aktif; ganjil berarti sudah terbatalkan.
  -- Hanya jurnal terakhir yang berstatus posted dan aktif yang dibalik.
  foreach eid in array coalesce(ids, '{}'::uuid[]) loop
    depth := 0; cur := eid;
    loop
      select id into nxt from journal_entries where reverses_id = cur order by created_at desc limit 1;
      exit when nxt is null;
      cur := nxt; depth := depth + 1;
    end loop;
    select status into est from journal_entries where id = cur;
    if est = 'posted' and depth % 2 = 0 then perform reverse_journal_entry(cur, d); n_rev := n_rev + 1; else n_skip := n_skip + 1; end if;
  end loop;

  for mv in select * from inventory_movements where invoice_id = inv.id and movement in ('in', 'out') order by created_at, id loop
    if mv.ingredient_id is not null then raise exception 'Faktur ini memiliki pergerakan bahan baku; pembatalan belum didukung'; end if;
    select * into pr from products where id = mv.product_id for update;
    select id into rid from journal_entries where reverses_id = mv.journal_entry_id order by created_at desc limit 1;
    if mv.movement = 'out' then
      update products set stock_qty = stock_qty + mv.qty, stock_value = stock_value + mv.total_cost, updated_at = now() where id = pr.id;
      insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, journal_entry_id, invoice_id, created_by)
        values (inv.business_id, pr.id, 'in', mv.qty, mv.unit_cost, mv.total_cost, d, rid, inv.id, auth.uid());
    else
      if pr.stock_qty < mv.qty or pr.stock_value < mv.total_cost then
        raise exception 'Stok % sudah terpakai (tersisa %). Batalkan penjualan yang memakai stok ini lebih dulu.', pr.name, pr.stock_qty;
      end if;
      update products set stock_qty = stock_qty - mv.qty, stock_value = stock_value - mv.total_cost, updated_at = now() where id = pr.id;
      insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, journal_entry_id, invoice_id, created_by)
        values (inv.business_id, pr.id, 'out', mv.qty, mv.unit_cost, mv.total_cost, d, rid, inv.id, auth.uid());
    end if;
    n_stock := n_stock + 1;
  end loop;

  update invoices set deleted_at = now(), void_reason = rsn, voided_at = now(), voided_by = auth.uid() where id = inv.id;
  return jsonb_build_object('reversed', n_rev, 'skipped', n_skip, 'stock_rows', n_stock, 'date', d);
end $$;

revoke all on function void_invoice(uuid, text, date) from public, anon;
grant execute on function void_invoice(uuid, text, date) to authenticated;
