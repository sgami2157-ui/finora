-- Tes rollback-only: matriks peran (owner/admin/accountant/staff/viewer) pada RPC dan tabel utama. HANYA untuk database uji terisolasi.
-- Mendokumentasikan perilaku SAAT INI (bukan keputusan desain): baris bertanda [KEPUTUSAN] adalah perilaku yang perlu dikonfirmasi pemilik.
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
  procedure_chk text;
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
  insert into m select 'staff', 'create_journal_entry [KEPUTUSAN: staff boleh jurnal manual]', 'ok', pg_temp.try(stf, format('select create_journal_entry(%L, ''S-1'', %L, ''x'', ''general'', %L::jsonb, true)', b, d, j_lines));
  insert into m select 'staff', 'adjust_stock [KEPUTUSAN: staff boleh opname/penyesuaian]', 'ok', pg_temp.try(stf, format('select adjust_stock(%L, %L, 40, 1000, %L, ''x'')', b, pid, d));
  insert into m select 'staff', 'ubah nama/kode/aktif akun bagan akun [KEPUTUSAN RISIKO: RLS accounts_upd mengizinkan staff]', 'ok', pg_temp.try(stf, 'update accounts set name = ''DIUBAH STAFF'' where code = ''4-1100''');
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
  insert into m select 'admin', 'ubah locked_until langsung [KEPUTUSAN RISIKO: melewati reopen_period dan riwayat penutupan]', 'ok', pg_temp.try(adm, format('update business_settings set locked_until = date ''2020-01-31'' where business_id = %L', b));
  insert into m select 'admin', 'reopen_period [hanya owner]', 'tolak', pg_temp.try(adm, format('select reopen_period(%L, date ''2020-01-31'', ''x'')', b));
  insert into m select 'admin', 'ubah business_members (hanya owner)', 'tolak', pg_temp.try(adm, format('update business_members set role = ''owner'' where user_id = %L', stf));

  insert into m select 'owner', 'reopen_period', 'tolak', pg_temp.try(own, format('select reopen_period(%L, date ''2020-01-31'', ''uji'')', b));  -- ditolak karena tidak ada periode terkunci (bukan karena peran)
  insert into m select 'staff', 'ubah role diri sendiri', 'tolak', pg_temp.try(stf, format('update business_members set role = ''owner'' where user_id = %L', stf));

  select string_agg(format('%s / %s: harap %s, hasil %s', role, op, expect, got), E'\n') into bad
    from m where (expect = 'ok' and got <> 'ok') or (expect = 'tolak' and got = 'ok');
  if bad is not null then raise exception E'GAGAL: perilaku peran menyimpang:\n%', bad; end if;
  -- Tidak ada baris yang hilang / status staf tidak berubah
  if (select role from business_members where user_id = stf) <> 'staff' then raise exception 'GAGAL: peran staf berubah'; end if;
  raise exception 'ROLLBACK_OK matriks peran (% pemeriksaan): viewer hanya baca; staff transaksi harian (+jurnal manual dan penyesuaian stok [KEPUTUSAN]); accountant void/ekuitas; admin tidak bisa reopen/ubah anggota; staff tidak bisa ubah locked_until atau perannya', (select count(*) from m);
end $$;
rollback;
