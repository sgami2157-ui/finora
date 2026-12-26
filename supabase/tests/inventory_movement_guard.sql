-- Tes rollback-only (0023): penjaga tulis langsung inventory_movements. HANYA untuk database uji terisolasi (butuh insert auth.users).
-- Hasil sukses = exception 'ROLLBACK_OK ...'. Bendera finora.* bertahan sepanjang transaksi, jadi tes mematikannya sebelum menguji penjaga.
begin;
insert into auth.users(id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','staff@test.local');
insert into business_members(business_id, user_id, role)
  select business_id, '00000000-0000-0000-0000-0000000000d1', 'staff' from business_members where role = 'owner' limit 1;
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  b uuid := (select business_id from business_members where role = 'owner' limit 1);
  c uuid; pid uuid; mv uuid; pur uuid; s1 uuid; q numeric; v numeric; n0 int; n1 int; sumq numeric; sumv numeric; staff uuid := '00000000-0000-0000-0000-0000000000d1';
  d date := jakarta_today(); inv_before int; ok boolean; msg text;
begin
  select id into c from cash_accounts where business_id = b and is_active limit 1;

  -- 1. Jalur resmi tetap berfungsi: stok masuk, jual (banyak baris), penyesuaian naik dan turun
  pid := create_product(b, 'UJI-GUARD-' || substr(gen_random_uuid()::text,1,6), null, 5000);
  pur := stock_in(b, pid, 10, 1000, d, 'Pemasok uji', null, c);
  s1 := create_sale(b, d, null, 'Pelanggan uji', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 3, 'unit_price', 5000)), 0, null, c);
  perform adjust_stock(b, pid, 6, null, d, 'uji turun');
  perform adjust_stock(b, pid, 8, 1100, d, 'uji naik');
  select stock_qty, stock_value into q, v from products where id = pid;
  select coalesce(sum(case movement when 'out' then -qty else qty end), 0), coalesce(sum(case movement when 'out' then -total_cost when 'in' then total_cost else case when qty < 0 then -total_cost else total_cost end end), 0)
    into sumq, sumv from inventory_movements where product_id = pid;
  if q <> sumq or v <> sumv then raise exception 'GAGAL: stok % / % tidak sama dengan jumlah pergerakan % / %', q, v, sumq, sumv; end if;
  select count(*) into n0 from inventory_movements where product_id = pid;
  if n0 <> 4 then raise exception 'GAGAL: jumlah pergerakan % (harus 4: masuk, keluar, 2 penyesuaian)', n0; end if;
  if exists (select 1 from inventory_movements where product_id = pid and (journal_entry_id is null or (movement <> 'adjustment' and invoice_id is null))) then
    raise exception 'GAGAL: pergerakan resmi tanpa tautan jurnal/faktur'; end if;
  select id into mv from inventory_movements where product_id = pid and movement = 'out';

  -- 2. Sebagai pemilik: INSERT/UPDATE/DELETE langsung ditolak
  perform set_config('finora.stock_write', '', true); perform set_config('finora.fin_write', '', true); perform set_config('finora.void_write', '', true);
  begin insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, created_by) values (b, pid, 'in', 5, 1, 5, d, auth.uid());
    raise exception 'GAGAL: INSERT langsung diterima (pemilik)'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin update inventory_movements set qty = 999 where id = mv; get diagnostics n1 = row_count;
    raise exception 'GAGAL: UPDATE qty langsung diterima (pemilik)'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin update inventory_movements set journal_entry_id = null where id = mv;
    raise exception 'GAGAL: UPDATE tautan jurnal diterima'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin update inventory_movements set invoice_id = null where id = mv;
    raise exception 'GAGAL: UPDATE tautan faktur diterima'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin delete from inventory_movements where id = mv;
    raise exception 'GAGAL: DELETE langsung diterima (pemilik)'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin delete from inventory_movements where product_id = pid;
    raise exception 'GAGAL: DELETE massal diterima'; exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;

  -- 2b. Dengan bendera aktif sekalipun, nilai tidak boleh diubah dan baris tidak boleh dihapus (hanya fungsi resmi yang mengisi tautan kosong)
  perform set_config('finora.stock_write', '1', true);
  begin update inventory_movements set qty = 999 where id = mv; raise exception 'GAGAL: UPDATE qty diterima saat bendera aktif';
    exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin update inventory_movements set invoice_id = (select id from invoices where id = pur) where id = mv; raise exception 'GAGAL: tautan faktur terisi dialihkan saat bendera aktif';
    exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin delete from inventory_movements where id = mv; raise exception 'GAGAL: DELETE diterima saat bendera aktif';
    exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  perform set_config('finora.stock_write', '', true);

  -- 3. Pergerakan dan stok tidak berubah setelah semua percobaan
  select count(*) into n1 from inventory_movements where product_id = pid;
  if n1 <> n0 then raise exception 'GAGAL: jumlah pergerakan berubah % -> %', n0, n1; end if;
  if (select qty from inventory_movements where id = mv) <> 3 then raise exception 'GAGAL: qty pergerakan berubah'; end if;
  select stock_qty, stock_value into q, v from products where id = pid;
  if q <> sumq or v <> sumv then raise exception 'GAGAL: stok berubah setelah percobaan manipulasi'; end if;

  -- 4. Sebagai staff: INSERT/UPDATE/DELETE langsung ditolak oleh trigger (RLS saja mengizinkan)
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  begin insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, created_by) values (b, pid, 'out', 1, 1, 1, d, auth.uid());
    raise exception 'GAGAL: INSERT langsung diterima (staff)';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; if sqlerrm not like 'Riwayat pergerakan stok%' then raise exception 'GAGAL: staff ditolak bukan oleh penjaga: %', sqlerrm; end if; end;
  begin update inventory_movements set total_cost = 0 where id = mv; raise exception 'GAGAL: UPDATE langsung diterima (staff)';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; if sqlerrm not like 'Riwayat pergerakan stok%' then raise exception 'GAGAL: staff UPDATE ditolak bukan oleh penjaga: %', sqlerrm; end if; end;
  -- staff tidak punya kebijakan DELETE: RLS membuang baris diam-diam (0 baris), bukan error. Yang penting: baris tetap ada.
  begin delete from inventory_movements where id = mv; get diagnostics n1 = row_count;
    if n1 <> 0 then raise exception 'GAGAL: DELETE langsung menghapus % baris (staff)', n1; end if;
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  if not exists (select 1 from inventory_movements where id = mv) then raise exception 'GAGAL: baris pergerakan hilang setelah DELETE staff'; end if;
  select count(*) into n1 from inventory_movements where business_id = b and product_id = pid;   -- staff masih bisa membaca
  if n1 <> n0 then raise exception 'GAGAL: staff tidak bisa membaca pergerakan'; end if;
  -- staff tetap dapat memakai fungsi resmi (penjualan) tanpa menyentuh tabel langsung
  s1 := create_sale(b, d, null, 'Pelanggan staff', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, c);
  perform set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where business_id = b and role = 'owner' limit 1), 'role', 'authenticated')::text, true);

  -- 5. Transaksi gagal tidak meninggalkan perubahan parsial (baris pertama sah, baris kedua melebihi stok)
  select stock_qty, stock_value into q, v from products where id = pid;
  select count(*) into n0 from inventory_movements where business_id = b; select count(*) into inv_before from invoices where business_id = b;
  begin
    perform create_sale(b, d, null, 'Pelanggan gagal', jsonb_build_array(
      jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000), jsonb_build_object('product_id', pid, 'qty', 9999, 'unit_price', 5000)), 0, null, c);
    raise exception 'GAGAL: penjualan melebihi stok diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin perform adjust_stock(b, pid, -1, null, d, 'tidak valid'); raise exception 'GAGAL: stok negatif diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  perform set_config('finora.stock_write', '', true);
  select count(*) into n1 from inventory_movements where business_id = b;
  if n1 <> n0 or (select count(*) from invoices where business_id = b) <> inv_before then raise exception 'GAGAL: transaksi gagal meninggalkan baris parsial (pergerakan % -> %)', n0, n1; end if;
  if (select stock_qty from products where id = pid) <> q or (select stock_value from products where id = pid) <> v then raise exception 'GAGAL: stok berubah oleh transaksi gagal'; end if;

  -- 6. Batalkan faktur (jalur resmi, menulis pergerakan kompensasi) tetap berfungsi dan stok konsisten
  perform void_invoice(s1, 'uji batal setelah penjaga', null);
  perform set_config('finora.stock_write', '', true); perform set_config('finora.fin_write', '', true); perform set_config('finora.void_write', '', true);
  select stock_qty, stock_value into q, v from products where id = pid;
  select coalesce(sum(case movement when 'out' then -qty else qty end), 0), coalesce(sum(case movement when 'out' then -total_cost when 'in' then total_cost else case when qty < 0 then -total_cost else total_cost end end), 0)
    into sumq, sumv from inventory_movements where product_id = pid;
  if q <> sumq or v <> sumv then raise exception 'GAGAL: stok % / % tidak sama dengan pergerakan % / % setelah void', q, v, sumq, sumv; end if;

  -- 7. Semua jurnal seimbang
  select count(*) into n1 from (select entry_id from journal_lines where business_id = b group by entry_id having sum(debit) <> sum(credit)) x;
  if n1 <> 0 then raise exception 'GAGAL: % jurnal timpang', n1; end if;
  raise exception 'ROLLBACK_OK INSERT/UPDATE/DELETE langsung ditolak (pemilik dan staff, juga saat bendera aktif), RPC resmi berfungsi (stok masuk, jual, penyesuaian naik/turun, batalkan faktur), stok = jumlah pergerakan, transaksi gagal tanpa efek parsial, jurnal seimbang';
end $$;
rollback;
