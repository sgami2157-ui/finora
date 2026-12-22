-- Tes rollback-only: matriks peran (owner/admin/accountant/staff/viewer) pada RPC dan tabel utama. HANYA untuk database uji terisolasi.
-- Matriks hak akses minimal setelah 0025 (S-5, S-6, S-10, opname). Setiap baris = satu izin yang diuji; 'tolak' juga memeriksa bahwa data tidak berubah.
-- Hasil sukses = exception 'ROLLBACK_OK ...'.
begin;
insert into auth.users(id, instance_id, aud, role, email)
  select ('00000000-0000-0000-0000-0000000000' || r.suffix)::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', r.nm || '@test.local'
  from (values ('e1','admin'),('e2','accountant'),('e3','staff'),('e4','viewer')) r(suffix, nm);
insert into business_members(business_id, user_id, role)
  select (select business_id from business_members where role = 'owner' limit 1), ('00000000-0000-0000-0000-0000000000' || r.suffix)::uuid, r.rl::member_role
  from (values ('e1','admin'),('e2','accountant'),('e3','staff'),('e4','viewer')) r(suffix, rl);
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;

-- try(): jalankan satu pernyataan sebagai pengguna tertentu; kembalikan 'ok' atau pesan galat (sub-transaksi per percobaan).
create function pg_temp.try(uid uuid, stmt text) returns text language plpgsql as $f$
declare n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('finora.stock_write', '', true); perform set_config('finora.fin_write', '', true); perform set_config('finora.void_write', '', true);
  perform set_config('finora.journal_ctx', '', true); perform set_config('finora.period_write', '', true);
  begin
    execute stmt;
    if stmt ~* '^\s*(update|delete)' then
      get diagnostics n = row_count;  -- RLS tanpa kebijakan membuang baris diam-diam: 0 baris = ditolak
      if n = 0 then return 'DITOLAK: 0 baris (RLS)'; end if;
    end if;
    return 'ok';
  exception when others then return 'DITOLAK: ' || sqlerrm; end;
end $f$;

do $$
declare
  b uuid := (select business_id from business_members where role = 'owner' limit 1);
  own uuid := (select user_id from business_members where role = 'owner' limit 1);
  adm uuid := '00000000-0000-0000-0000-0000000000e1'; acc uuid := '00000000-0000-0000-0000-0000000000e2';
  stf uuid := '00000000-0000-0000-0000-0000000000e3'; vwr uuid := '00000000-0000-0000-0000-0000000000e4';
  c uuid; pid uuid; d date := jakarta_today(); r text; bad text := ''; inv_acc uuid; inv_adm uuid; inv_stf uuid; inv_vwr uuid; j_lines text;
  kas uuid; jual uuid;
  procedure_chk text; inv_cr uuid; c2 uuid; draft_j uuid; posted_j uuid; req1 uuid;
begin
  select id into c from cash_accounts where business_id = b and is_active limit 1;
  pid := create_product(b, 'UJI-ROLE-' || substr(gen_random_uuid()::text,1,6), null, 5000);
  perform stock_in(b, pid, 50, 1000, d, 'Pemasok uji', null, c);
  select a.id into kas from accounts a where a.business_id = b and a.is_cash and a.is_active limit 1;
  select a.id into jual from accounts a where a.business_id = b and a.type = 'revenue' limit 1;
  j_lines := format('[{"account_id":"%s","debit":100,"credit":0},{"account_id":"%s","debit":0,"credit":100}]', kas, jual);

  inv_acc := create_sale(b, d, null, 'P1', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, c);
  inv_adm := create_sale(b, d, null, 'P2', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, c);
  inv_stf := create_sale(b, d, null, 'P3', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, c);
  inv_vwr := create_sale(b, d, null, 'P4', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, c);

  -- bahan tambahan (dibuat sebagai pemilik, di luar role authenticated-terbatas tidak perlu: pemilik sah)
  inv_cr := create_sale(b, d, null, 'PKredit', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000)), 0, null, null);
  c2 := create_cash_account(b, 'Kas Uji 2', 'cash', null, null, 0, d);
  draft_j := create_journal_entry(b, 'DRF-1', d, 'draft akuntan', 'general', j_lines::jsonb, false);
  posted_j := create_journal_entry(b, 'PST-1', d, 'posted untuk uji', 'general', j_lines::jsonb, true);
  select id into req1 from stock_adjustment_requests where false;
  req1 := request_stock_adjustment(b, pid, 7, null, d, 'hitung awal');
  -- fungsi bantu: bandingkan hasil dengan harapan ('ok' atau 'tolak')
  create temp table m(role text, op text, expect text, got text);
  insert into m select 'viewer', 'baca produk', 'ok', pg_temp.try(vwr, format('select count(*) from products where business_id = %L', b));
  insert into m select 'viewer', 'create_product', 'tolak', pg_temp.try(vwr, format('select create_product(%L, ''X'', null, 1000)', b));
  insert into m select 'viewer', 'stock_in', 'tolak', pg_temp.try(vwr, format('select stock_in(%L, %L, 1, 1000, %L, ''S'', null, %L)', b, pid, d, c));
  insert into m select 'viewer', 'create_sale', 'tolak', pg_temp.try(vwr, format('select create_sale(%L, %L, null, ''P'', %L::jsonb, 0, null, %L)', b, d, jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000))::text, c));
  insert into m select 'viewer', 'create_journal_entry', 'tolak', pg_temp.try(vwr, format('select create_journal_entry(%L, ''V-1'', %L, ''x'', ''general'', %L::jsonb, true)', b, d, j_lines));
  insert into m select 'viewer', 'adjust_stock', 'tolak', pg_temp.try(vwr, format('select adjust_stock(%L, %L, 10, 1000, %L, ''x'')', b, pid, d));
  insert into m select 'viewer', 'void_invoice', 'tolak', pg_temp.try(vwr, format('select void_invoice(%L, ''uji'', null)', inv_vwr));
  insert into m select 'viewer', 'close_month', 'tolak', pg_temp.try(vwr, format('select close_month(%L, date ''2020-01-01'')', b));

  insert into m select 'staff', 'create_product', 'ok', pg_temp.try(stf, format('select create_product(%L, ''S-PROD'', null, 1000)', b));
  insert into m select 'staff', 'stock_in', 'ok', pg_temp.try(stf, format('select stock_in(%L, %L, 1, 1000, %L, ''S'', null, %L)', b, pid, d, c));
  insert into m select 'staff', 'create_sale', 'ok', pg_temp.try(stf, format('select create_sale(%L, %L, null, ''P'', %L::jsonb, 0, null, %L)', b, d, jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 5000))::text, c));
  insert into m select 'staff', 'create_journal_entry (jurnal manual) [S-6]', 'tolak', pg_temp.try(stf, format('select create_journal_entry(%L, ''S-1'', %L, ''x'', ''general'', %L::jsonb, true)', b, d, j_lines));
  insert into m select 'staff', 'adjust_stock langsung [opname]', 'tolak', pg_temp.try(stf, format('select adjust_stock(%L, %L, 40, 1000, %L, ''x'')', b, pid, d));
  insert into m select 'staff', 'ubah nama akun [S-5]', 'tolak', pg_temp.try(stf, 'update accounts set name = ''DIUBAH STAFF'' where code = ''4-1100'''); insert into m select 'staff', 'ubah kode akun [S-5]', 'tolak', pg_temp.try(stf, 'update accounts set code = ''9-9999'' where code = ''4-1100'''); insert into m select 'staff', 'ubah tipe akun [S-5]', 'tolak', pg_temp.try(stf, 'update accounts set type = ''expense'' where code = ''4-1100'''); insert into m select 'staff', 'nonaktifkan akun [S-5]', 'tolak', pg_temp.try(stf, 'update accounts set is_active = false where code = ''4-1100'''); insert into m select 'staff', 'tambah akun [S-5]', 'tolak', pg_temp.try(stf, format('insert into accounts(business_id, code, name, type, normal_balance) values (%L, ''9-9001'', ''Akun staf'', ''expense'', ''debit'')', b));
  insert into m select 'staff', 'void_invoice', 'tolak', pg_temp.try(stf, format('select void_invoice(%L, ''uji'', null)', inv_stf));
  insert into m select 'staff', 'record_owner_equity', 'tolak', pg_temp.try(stf, format('select record_owner_equity(%L, %L, ''capital'', 1000, %L, ''x'')', b, c, d));
  insert into m select 'staff', 'close_month', 'tolak', pg_temp.try(stf, format('select close_month(%L, date ''2020-01-01'')', b));
  insert into m select 'staff', 'reopen_period', 'tolak', pg_temp.try(stf, format('select reopen_period(%L, date ''2020-01-31'', ''x'')', b));
  insert into m select 'staff', 'bank_begin', 'tolak', pg_temp.try(stf, format('select bank_begin(%L, %L)', b, c));
  insert into m select 'staff', 'ubah locked_until langsung', 'tolak', pg_temp.try(stf, format('update business_settings set locked_until = null where business_id = %L', b));

  insert into m select 'accountant', 'void_invoice', 'ok', pg_temp.try(acc, format('select void_invoice(%L, ''uji akuntan'', null)', inv_acc));
  insert into m select 'accountant', 'record_owner_equity', 'ok', pg_temp.try(acc, format('select record_owner_equity(%L, %L, ''capital'', 1000, %L, ''x'')', b, c, d));
  insert into m select 'accountant', 'close_month', 'tolak', pg_temp.try(acc, format('select close_month(%L, date ''2020-01-01'')', b));
  insert into m select 'accountant', 'reopen_period', 'tolak', pg_temp.try(acc, format('select reopen_period(%L, date ''2020-01-31'', ''x'')', b));

  insert into m select 'admin', 'void_invoice', 'ok', pg_temp.try(adm, format('select void_invoice(%L, ''uji admin'', null)', inv_adm));
  insert into m select 'admin', 'ubah locked_until langsung [S-10]', 'tolak', pg_temp.try(adm, format('update business_settings set locked_until = date ''2020-01-31'' where business_id = %L', b)); insert into m select 'admin', 'hapus business_settings [S-10]', 'tolak', pg_temp.try(adm, format('delete from business_settings where business_id = %L', b));
  insert into m select 'admin', 'reopen_period [hanya owner]', 'tolak', pg_temp.try(adm, format('select reopen_period(%L, date ''2020-01-31'', ''x'')', b));
  insert into m select 'admin', 'ubah business_members (hanya owner)', 'tolak', pg_temp.try(adm, format('update business_members set role = ''owner'' where user_id = %L', stf));

  insert into m select 'owner', 'reopen_period', 'tolak', pg_temp.try(own, format('select reopen_period(%L, date ''2020-01-31'', ''uji'')', b));  -- ditolak karena tidak ada periode terkunci (bukan karena peran)
  insert into m select 'staff', 'ubah role diri sendiri', 'tolak', pg_temp.try(stf, format('update business_members set role = ''owner'' where user_id = %L', stf));

  -- === izin tambahan 0025 ===
  -- staf: transaksi harian yang sah tetap jalan (jurnal otomatis lewat konteks sistem)
  insert into m select 'staff', 'record_payment (piutang) tetap jalan', 'ok', pg_temp.try(stf, format('select record_payment(%L, %L, 1000, %L)', inv_cr, c, d));
  insert into m select 'staff', 'record_transfer tetap jalan', 'ok', pg_temp.try(stf, format('select record_transfer(%L, %L, %L, 100, %L)', b, c, c2, d));
  -- staf: jalur tabel langsung untuk jurnal ditutup
  insert into m select 'staff', 'INSERT langsung journal_entries [S-6]', 'tolak', pg_temp.try(stf, format('insert into journal_entries(business_id, number, entry_date, description, kind, created_by) values (%L, ''S-DIR'', %L, ''x'', ''general'', %L)', b, d, stf));
  insert into m select 'staff', 'posting draft jurnal akuntan [S-6]', 'tolak', pg_temp.try(stf, format('select post_journal_entry(%L)', draft_j));
  insert into m select 'staff', 'ubah draft jurnal langsung [S-6]', 'tolak', pg_temp.try(stf, format('update journal_entries set description = ''x'' where id = %L', draft_j));
  insert into m select 'staff', 'tambah baris ke draft jurnal [S-6]', 'tolak', pg_temp.try(stf, format('insert into journal_lines(business_id, entry_id, account_id, debit, credit) values (%L, %L, %L, 1, 0)', b, draft_j, kas));
  insert into m select 'staff', 'tandai jurnal posted sebagai reversed langsung [S-6]', 'tolak', pg_temp.try(stf, format('update journal_entries set status = ''reversed'' where id = %L', posted_j));
  insert into m select 'staff', 'reverse_journal_entry [S-6]', 'tolak', pg_temp.try(stf, format('select reverse_journal_entry(%L, %L)', posted_j, d));
  insert into m select 'staff', 'create_cash_account [S-5]', 'tolak', pg_temp.try(stf, format('select create_cash_account(%L, ''Kas Staf'', ''cash'', null, null, 0, %L)', b, d));
  -- staf: opname lewat permintaan
  insert into m select 'staff', 'request_stock_adjustment', 'ok', pg_temp.try(stf, format('select request_stock_adjustment(%L, %L, 7, null, %L, ''hitung'')', b, pid, d));
  insert into m select 'staff', 'review_stock_adjustment [opname]', 'tolak', pg_temp.try(stf, format('select review_stock_adjustment(%L, true, ''x'')', req1));
  insert into m select 'staff', 'UPDATE langsung permintaan opname', 'tolak', pg_temp.try(stf, format('update stock_adjustment_requests set status = ''approved'' where id = %L', req1));
  insert into m select 'staff', 'DELETE permintaan opname', 'tolak', pg_temp.try(stf, format('delete from stock_adjustment_requests where id = %L', req1));
  insert into m select 'viewer', 'request_stock_adjustment', 'tolak', pg_temp.try(vwr, format('select request_stock_adjustment(%L, %L, 7, null, %L, ''x'')', b, pid, d));
  -- akuntan: izin sah
  insert into m select 'accountant', 'create_journal_entry (jurnal manual)', 'ok', pg_temp.try(acc, format('select create_journal_entry(%L, ''A-1'', %L, ''manual akuntan'', ''general'', %L::jsonb, true)', b, d, j_lines));
  insert into m select 'accountant', 'ubah nama akun', 'ok', pg_temp.try(acc, 'update accounts set name = name where code = ''4-1100''');
  insert into m select 'accountant', 'review_stock_adjustment (setujui)', 'ok', pg_temp.try(acc, format('select review_stock_adjustment(%L, true, ''ok'')', req1));
  insert into m select 'accountant', 'review ulang permintaan yang sudah diproses', 'tolak', pg_temp.try(acc, format('select review_stock_adjustment(%L, false, ''x'')', req1));
  insert into m select 'accountant', 'adjust_stock', 'ok', pg_temp.try(acc, format('select adjust_stock(%L, %L, 3, 1000, %L, ''x'')', b, pid, d));
  insert into m select 'accountant', 'ubah locked_until langsung [S-10]', 'tolak', pg_temp.try(acc, format('update business_settings set locked_until = null where business_id = %L', b));
  -- periode: alur resmi
  insert into m select 'admin', 'close_month (resmi)', 'ok', pg_temp.try(adm, format('select close_month(%L, date ''2020-01-01'')', b));
  insert into m select 'owner', 'ubah locked_until langsung [S-10]', 'tolak', pg_temp.try(own, format('update business_settings set locked_until = null where business_id = %L', b));
  insert into m select 'owner', 'hapus business_settings [S-10]', 'tolak', pg_temp.try(own, format('delete from business_settings where business_id = %L', b));
  insert into m select 'owner', 'ubah business_type (kolom lain tetap boleh)', 'ok', pg_temp.try(own, format('update business_settings set business_type = business_type where business_id = %L', b));
  insert into m select 'admin', 'reopen_period [hanya owner]', 'tolak', pg_temp.try(adm, format('select reopen_period(%L, null, ''uji admin'')', b));
  if (select locked_until from business_settings where business_id = b) is distinct from date '2020-01-31' then raise exception 'GAGAL: locked_until berubah lewat jalur langsung'; end if;
  insert into m select 'owner', 'reopen_period (resmi, beralasan)', 'ok', pg_temp.try(own, format('select reopen_period(%L, null, ''uji alur resmi'')', b));
  if (select locked_until from business_settings where business_id = b) is not null then raise exception 'GAGAL: reopen_period resmi tidak membuka kunci'; end if;
  if not exists (select 1 from period_closings where business_id = b and action = 'reopen' and note = 'uji alur resmi') then raise exception 'GAGAL: reopen tidak tercatat di period_closings'; end if;
  -- nama akun tidak berubah oleh staf
  if exists (select 1 from accounts where business_id = b and (name = 'DIUBAH STAFF' or code in ('9-9999','9-9001'))) then raise exception 'GAGAL: akun diubah staf'; end if;
  if exists (select 1 from journal_entries where business_id = b and number in ('S-1','S-DIR')) then raise exception 'GAGAL: jurnal manual staf tercipta'; end if;

  select string_agg(format('%s / %s: harap %s, hasil %s', role, op, expect, got), E'\n') into bad
    from m where (expect = 'ok' and got <> 'ok') or (expect = 'tolak' and got = 'ok');
  if bad is not null then raise exception E'GAGAL: perilaku peran menyimpang:\n%', bad; end if;
  -- Tidak ada baris yang hilang / status staf tidak berubah
  if (select role from business_members where user_id = stf) <> 'staff' then raise exception 'GAGAL: peran staf berubah'; end if;
  raise exception 'ROLLBACK_OK matriks peran (% pemeriksaan): viewer hanya baca; staff hanya transaksi harian (jurnal otomatis tetap jalan) dan permintaan opname, tanpa jurnal manual/akun/adjust_stock; locked_until hanya lewat close_month/reopen_period; owner dapat membuka kembali periode', (select count(*) from m);
end $$;
rollback;
