-- Tes adversarial rollback-only (Phase 0 Final Review, Task 2): penjaga 0023 + bendera transaksi-lokal + permintaan opname + TRUNCATE.
-- HANYA untuk database uji terisolasi. Sukses = exception 'ROLLBACK_OK ...'.
begin;
insert into auth.users(id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000f1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','owner2@test.local'),
  ('00000000-0000-0000-0000-0000000000f2','00000000-0000-0000-0000-000000000000','authenticated','authenticated','acc@test.local'),
  ('00000000-0000-0000-0000-0000000000f3','00000000-0000-0000-0000-000000000000','authenticated','authenticated','stf@test.local');
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' and user_id = '00000000-0000-0000-0000-0000000000c1' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  own1 uuid := '00000000-0000-0000-0000-0000000000c1'; own2 uuid := '00000000-0000-0000-0000-0000000000f1';
  acc uuid := '00000000-0000-0000-0000-0000000000f2'; stf uuid := '00000000-0000-0000-0000-0000000000f3';
  b1 uuid; b2 uuid; c1 uuid; c2 uuid; p1 uuid; p2 uuid; d date := jakarta_today(); r text; n int;
  q0 numeric; v0 numeric; mv0 int; jr0 int; inv0 int; req uuid; bad text;
  function_list text;
  procedure_dummy int;
begin
  b1 := (select business_id from business_members where user_id = own1 limit 1);
  perform set_config('request.jwt.claims', json_build_object('sub', own2, 'role', 'authenticated')::text, true);
  b2 := create_business('Usaha Lawan');
  c2 := create_cash_account(b2, 'Kas Lawan', 'cash', null, null, 0, d);
  p2 := create_product(b2, 'LAWAN-' || substr(gen_random_uuid()::text,1,6), null, 5000);
  perform stock_in(b2, p2, 10, 1000, d, 'x', null, c2);
  perform set_config('request.jwt.claims', json_build_object('sub', own1, 'role', 'authenticated')::text, true);
  select id into c1 from cash_accounts where business_id = b1 and is_active limit 1;
  p1 := create_product(b1, 'ADV-' || substr(gen_random_uuid()::text,1,6), null, 5000);
  perform stock_in(b1, p1, 10, 1000, d, 'x', null, c1);
  -- anggota tambahan bisnis 1 (sebagai pemilik sah)
  reset role;
  insert into business_members(business_id, user_id, role) values (b1, acc, 'accountant'), (b1, stf, 'staff');
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', own1, 'role', 'authenticated')::text, true);

  -- 1. Lintas-tenant: pemilik bisnis 1 tidak dapat memakai produk/rekening bisnis 2 lewat RPC
  select stock_qty, stock_value into q0, v0 from products where id = p2;   -- tak terlihat: RLS
  if found then raise exception 'GAGAL: pemilik bisnis 1 dapat membaca produk bisnis 2'; end if;
  r := null;
  begin perform create_sale(b1, d, null, 'x', jsonb_build_array(jsonb_build_object('product_id', p2, 'qty', 1, 'unit_price', 5000)), 0, null, c1); r := 'ok';
  exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: penjualan memakai produk bisnis lain diterima'; end if;
  begin perform create_sale(b2, d, null, 'x', jsonb_build_array(jsonb_build_object('product_id', p2, 'qty', 1, 'unit_price', 5000)), 0, null, c2); r := 'ok';
  exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: penjualan di bisnis orang lain diterima'; end if;
  begin perform stock_in(b2, p2, 1, 1000, d, 'x', null, c2); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: stock_in di bisnis orang lain diterima'; end if;
  begin perform adjust_stock(b2, p2, 1, 1000, d, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: adjust_stock di bisnis orang lain diterima'; end if;
  begin perform adjust_stock(b1, p2, 1, 1000, d, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: adjust_stock bisnis 1 dengan produk bisnis 2 diterima'; end if;

  -- 2. Masukan jahat pada fungsi yang membuka jendela bendera: qty negatif/nol, harga negatif, stok masuk negatif
  select stock_qty, stock_value into q0, v0 from products where id = p1;
  select count(*) into mv0 from inventory_movements where business_id = b1;
  select count(*) into jr0 from journal_entries where business_id = b1; select count(*) into inv0 from invoices where business_id = b1;
  begin perform create_sale(b1, d, null, 'x', jsonb_build_array(jsonb_build_object('product_id', p1, 'qty', -5, 'unit_price', 5000)), 0, null, c1); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: penjualan qty negatif diterima'; end if;
  begin perform create_sale(b1, d, null, 'x', jsonb_build_array(jsonb_build_object('product_id', p1, 'qty', 0, 'unit_price', 5000)), 0, null, c1); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: penjualan qty nol diterima'; end if;
  begin perform stock_in(b1, p1, -3, 1000, d, 'x', null, c1); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: stock_in negatif diterima'; end if;
  begin perform stock_in(b1, p1, 3, -1000, d, 'x', null, c1); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: stock_in harga negatif diterima'; end if;
  begin perform adjust_stock(b1, p1, -1, 1000, d, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: adjust_stock negatif diterima'; end if;
  -- 2b. Kegagalan di tengah adjust_stock (kenaikan tanpa harga pada stok 0 tidak berlaku; pakai tanggal terkunci) tidak parsial
  select count(*) into n from inventory_movements where business_id = b1;
  if n <> mv0 or (select count(*) from journal_entries where business_id = b1) <> jr0 or (select count(*) from invoices where business_id = b1) <> inv0 then
    raise exception 'GAGAL: masukan jahat meninggalkan pergerakan/jurnal/faktur parsial'; end if;
  if (select stock_qty from products where id = p1) <> q0 or (select stock_value from products where id = p1) <> v0 then raise exception 'GAGAL: stok berubah oleh masukan jahat'; end if;

  -- 3. Bendera tidak dapat dipakai lewat RPC terbuka: peran klien tidak bisa menulis langsung walau meniru urutan fungsi lain.
  --    (a) Setelah RPC resmi selesai, bendera stok/jurnal/periode sudah direset; (b) tidak ada fungsi publik yang menerima nama bendera dari klien.
  perform adjust_stock(b1, p1, 8, null, d, 'uji bendera');
  if coalesce(current_setting('finora.stock_write', true), '') <> '' then raise exception 'GAGAL: finora.stock_write tidak direset setelah adjust_stock'; end if;
  if coalesce(current_setting('finora.journal_ctx', true), '') <> '' then raise exception 'GAGAL: finora.journal_ctx tidak direset'; end if;
  if coalesce(current_setting('finora.period_write', true), '') <> '' then raise exception 'GAGAL: finora.period_write tidak direset'; end if;
  -- (b) hanya fungsi dalam daftar putih yang boleh memanggil set_config pada bendera finora.*
  select string_agg(p.proname, ',' order by p.proname) into function_list from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc ~ 'set_config\(\s*''finora\.' and p.proname not in (
      'adjust_stock','bank_begin','close_month','close_year','create_invoice','create_sale','record_payment','record_transfer','reopen_period','review_stock_adjustment','review_waste','stock_in','void_invoice','post_statement_item','bank_finish','reverse_journal_entry','create_journal_entry','record_owner_equity','record_waste');
  if function_list is not null then raise exception 'GAGAL: fungsi tak terdaftar mengatur bendera finora.*: %', function_list; end if;
  -- tidak ada fungsi publik yang mengeksekusi SQL dinamis dari parameter, atau menerima nama konfigurasi
  select string_agg(p.proname, ',') into function_list from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and (p.prosrc ~* '\mexecute\M\s+(format|\$|p_|''.*\|\|)' or p.prosrc ~* 'set_config\(\s*p_');
  if function_list is not null then raise exception 'GAGAL: fungsi publik memakai SQL dinamis / set_config dari parameter: %', function_list; end if;

  -- 4. Pengguna login tidak punya TRUNCATE/TRIGGER (TRUNCATE melewati RLS dan seluruh penjaga)
  begin execute 'truncate inventory_movements'; raise exception 'GAGAL: TRUNCATE inventory_movements diterima';
  exception when insufficient_privilege then null; end;
  begin execute 'truncate journal_entries cascade'; raise exception 'GAGAL: TRUNCATE journal_entries diterima';
  exception when insufficient_privilege then null; end;
  begin execute 'truncate audit_logs'; raise exception 'GAGAL: TRUNCATE audit_logs diterima';
  exception when insufficient_privilege then null; end;
  begin execute 'insert into audit_logs(business_id, table_name, action) values (null, ''x'', ''INSERT'')'; raise exception 'GAGAL: INSERT langsung audit_logs diterima';
  exception when insufficient_privilege then null; end;

  -- 5. Permintaan opname: integritas dan atomisitas
  perform set_config('request.jwt.claims', json_build_object('sub', stf, 'role', 'authenticated')::text, true);
  req := request_stock_adjustment(b1, p1, 5, null, d, 'hitung staf');
  begin perform request_stock_adjustment(b1, p1, -2, null, d, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: permintaan qty negatif diterima'; end if;
  begin perform request_stock_adjustment(b1, p2, 5, null, d, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: permintaan memakai produk bisnis lain diterima'; end if;
  begin insert into stock_adjustment_requests(business_id, product_id, counted_qty, count_date, status) values (b1, p1, 1, d, 'approved'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: staf menyisipkan permintaan berstatus approved'; end if;
  -- permintaan tidak mengubah stok/jurnal
  if (select stock_qty from products where id = p1) <> 8 then raise exception 'GAGAL: permintaan staf mengubah stok'; end if;
  -- akuntan: tidak dapat mengubah isi atau memberi status langsung tanpa review (bypass adjust_stock)
  perform set_config('request.jwt.claims', json_build_object('sub', acc, 'role', 'authenticated')::text, true);
  begin update stock_adjustment_requests set status = 'approved' where id = req; get diagnostics n = row_count; r := case when n = 0 then 'ditolak' else 'ok' end; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: status approved diberikan langsung tanpa memposting penyesuaian'; end if;
  begin update stock_adjustment_requests set counted_qty = 1000 where id = req; get diagnostics n = row_count; r := case when n = 0 then 'ditolak' else 'ok' end; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: isi permintaan diubah langsung'; end if;
  -- persetujuan gagal (stok sudah sama dengan hasil hitung) harus membiarkan permintaan tetap pending dan tanpa jurnal baru
  perform set_config('request.jwt.claims', json_build_object('sub', stf, 'role', 'authenticated')::text, true);
  req := request_stock_adjustment(b1, p1, 8, null, d, 'sama dengan stok');
  perform set_config('request.jwt.claims', json_build_object('sub', acc, 'role', 'authenticated')::text, true);
  select count(*) into jr0 from journal_entries where business_id = b1; select count(*) into mv0 from inventory_movements where business_id = b1;
  begin perform review_stock_adjustment(req, true, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: persetujuan permintaan tanpa selisih diterima'; end if;
  if (select status from stock_adjustment_requests where id = req) <> 'pending' then raise exception 'GAGAL: status berubah walau persetujuan gagal'; end if;
  if (select count(*) from journal_entries where business_id = b1) <> jr0 or (select count(*) from inventory_movements where business_id = b1) <> mv0 then raise exception 'GAGAL: persetujuan gagal meninggalkan jurnal/pergerakan'; end if;
  -- penolakan tidak memposting apa pun
  perform review_stock_adjustment(req, false, 'tidak perlu');
  if (select status from stock_adjustment_requests where id = req) <> 'rejected' then raise exception 'GAGAL: penolakan tidak tercatat'; end if;
  if (select count(*) from journal_entries where business_id = b1) <> jr0 then raise exception 'GAGAL: penolakan memposting jurnal'; end if;
  -- persetujuan sah: satu jurnal + satu pergerakan + stok sesuai + status approved, dalam satu transaksi
  perform set_config('request.jwt.claims', json_build_object('sub', stf, 'role', 'authenticated')::text, true);
  req := request_stock_adjustment(b1, p1, 5, null, d, 'selisih nyata');
  perform set_config('request.jwt.claims', json_build_object('sub', acc, 'role', 'authenticated')::text, true);
  perform review_stock_adjustment(req, true, 'setuju');
  if (select stock_qty from products where id = p1) <> 5 then raise exception 'GAGAL: stok setelah persetujuan <> 5'; end if;
  if (select count(*) from journal_entries where business_id = b1) <> jr0 + 1 or (select count(*) from inventory_movements where business_id = b1) <> mv0 + 1 then raise exception 'GAGAL: persetujuan tidak menghasilkan tepat satu jurnal dan satu pergerakan'; end if;
  if (select status from stock_adjustment_requests where id = req) <> 'approved' then raise exception 'GAGAL: status bukan approved'; end if;
  begin perform review_stock_adjustment(req, true, 'dua kali'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: permintaan yang sama diposting dua kali'; end if;
  -- lintas-tenant: pemilik bisnis 2 tidak dapat memproses/melihat permintaan bisnis 1
  perform set_config('request.jwt.claims', json_build_object('sub', own2, 'role', 'authenticated')::text, true);
  if exists (select 1 from stock_adjustment_requests where business_id = b1) then raise exception 'GAGAL: bisnis lain dapat membaca permintaan opname'; end if;
  begin perform review_stock_adjustment(req, false, 'x'); r := 'ok'; exception when others then r := 'ditolak'; end;
  if r = 'ok' then raise exception 'GAGAL: bisnis lain memproses permintaan'; end if;

  raise exception 'ROLLBACK_OK adversarial: lintas-tenant, masukan jahat tanpa efek parsial, bendera direset dan hanya fungsi daftar-putih yang mengaturnya, tanpa SQL dinamis dari parameter, TRUNCATE/INSERT audit ditolak, permintaan opname atomik dan tak bisa melewati review';
end $$;
rollback;
