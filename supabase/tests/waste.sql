-- Tes rollback-only (0026): pencatatan waste. HANYA untuk database uji terisolasi. Sukses = exception 'ROLLBACK_OK ...'.
begin;
insert into auth.users(id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000f3','00000000-0000-0000-0000-000000000000','authenticated','authenticated','staff@test.local'),
  ('00000000-0000-0000-0000-0000000000f4','00000000-0000-0000-0000-000000000000','authenticated','authenticated','viewer@test.local');
insert into business_members(business_id, user_id, role)
  select business_id, '00000000-0000-0000-0000-0000000000f3', 'staff' from business_members where role = 'owner' limit 1;
insert into business_members(business_id, user_id, role)
  select business_id, '00000000-0000-0000-0000-0000000000f4', 'viewer' from business_members where role = 'owner' limit 1;
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
create function pg_temp.try(uid uuid, stmt text) returns text language plpgsql as $f$
declare n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('finora.stock_write', '', true); perform set_config('finora.waste_write', '', true); perform set_config('finora.journal_ctx', '', true);
  begin
    execute stmt;
    if stmt ~* '^\s*(update|delete)' then get diagnostics n = row_count; if n = 0 then return 'DITOLAK: 0 baris'; end if; end if;
    return 'ok';
  exception when others then return 'DITOLAK: ' || sqlerrm; end;
end $f$;
do $$
declare
  b uuid := (select business_id from business_members where role = 'owner' limit 1);
  own uuid := (select user_id from business_members where role = 'owner' limit 1);
  stf uuid := '00000000-0000-0000-0000-0000000000f3'; vwr uuid := '00000000-0000-0000-0000-0000000000f4';
  c uuid; pid uuid; d date := jakarta_today(); w uuid; q0 numeric; v0 numeric; q1 numeric; v1 numeric; dr numeric; cr numeric; r text;
  nm int; nj int; nw int; sumq numeric; sumv numeric; wst uuid; inv uuid; rq uuid;
begin
  select id into c from cash_accounts where business_id = b and is_active limit 1;
  pid := create_product(b, 'UJI-WASTE-' || substr(gen_random_uuid()::text,1,6), null, 5000);
  perform stock_in(b, pid, 10, 1000, d, 'Pemasok uji', null, c);
  select stock_qty, stock_value into q0, v0 from products where id = pid;

  -- 1. jalur resmi (owner): stok, nilai, jurnal, pergerakan, log konsisten
  w := record_waste(b, pid, 3, d, 'kedaluwarsa', 'uji');
  select stock_qty, stock_value into q1, v1 from products where id = pid;
  if q1 <> q0 - 3 or v1 <> v0 - 3000 then raise exception 'GAGAL: stok/nilai setelah waste % / % (harap 7 / 7000)', q1, v1; end if;
  select id into wst from accounts where business_id = b and code = '6-1700'; select id into inv from accounts where business_id = b and code = '1-1400';
  if wst is null then raise exception 'GAGAL: akun 6-1700 tidak dibuat'; end if;
  select sum(l.debit), sum(l.credit) into dr, cr from journal_lines l join journal_entries e on e.id = l.entry_id join waste_logs g on g.journal_entry_id = e.id where g.id = w;
  if dr <> 3000 or cr <> 3000 then raise exception 'GAGAL: jurnal waste tidak seimbang / salah nilai % %', dr, cr; end if;
  if not exists (select 1 from journal_lines l join waste_logs g on g.journal_entry_id = l.entry_id where g.id = w and l.account_id = wst and l.debit = 3000)
     or not exists (select 1 from journal_lines l join waste_logs g on g.journal_entry_id = l.entry_id where g.id = w and l.account_id = inv and l.credit = 3000) then
    raise exception 'GAGAL: akun jurnal waste salah'; end if;
  if (select status from journal_entries e join waste_logs g on g.journal_entry_id = e.id where g.id = w) <> 'posted' then raise exception 'GAGAL: jurnal waste tidak posted'; end if;
  select coalesce(sum(case movement when 'out' then -qty else qty end),0) into sumq from inventory_movements where product_id = pid;
  if sumq <> q1 then raise exception 'GAGAL: jumlah pergerakan % <> stok %', sumq, q1; end if;
  if (select m.qty from inventory_movements m join waste_logs g on g.movement_id = m.id where g.id = w) <> -3 then raise exception 'GAGAL: pergerakan waste harus negatif'; end if;
  -- waste kedua memakai akun 6-1700 yang sama (tidak duplikat)
  perform record_waste(b, pid, 7, d, 'rusak', null);
  if (select count(*) from accounts where business_id = b and code = '6-1700') <> 1 then raise exception 'GAGAL: akun 6-1700 duplikat'; end if;
  select stock_qty, stock_value into q1, v1 from products where id = pid;
  if q1 <> 0 or v1 <> 0 then raise exception 'GAGAL: waste seluruh stok harus menghabiskan nilai: % / %', q1, v1; end if;
  if (select count(*) from journal_entries where business_id = b and status = 'posted') <> (select count(*) from journal_entries where business_id = b and status in ('posted','reversed')) then raise exception 'GAGAL'; end if;

  -- 2. input buruk ditolak tanpa efek sebagian
  perform stock_in(b, pid, 5, 1000, d, 'Pemasok uji', null, c);
  select count(*) into nm from inventory_movements where product_id = pid; select count(*) into nj from journal_entries where business_id = b; select count(*) into nw from waste_logs where business_id = b;
  select stock_qty, stock_value into q0, v0 from products where id = pid;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 6, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: melebihi stok diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 0, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: qty 0 diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, %L, -1, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: qty negatif diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 1, %L, ''karangan'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: alasan tak valid diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d + 3)); if r not like 'DITOLAK%' then raise exception 'GAGAL: tanggal masa depan diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, gen_random_uuid(), 1, %L, ''rusak'', null)', b, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: produk fiktif diterima'; end if;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 1, %L, null, null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: alasan null diterima'; end if;
  if (select count(*) from inventory_movements where product_id = pid) <> nm or (select count(*) from journal_entries where business_id = b) <> nj or (select count(*) from waste_logs where business_id = b) <> nw then
    raise exception 'GAGAL: input buruk meninggalkan efek sebagian'; end if;
  if (select stock_qty from products where id = pid) <> q0 or (select stock_value from products where id = pid) <> v0 then raise exception 'GAGAL: stok berubah oleh input buruk'; end if;

  -- 3. peran
  r := pg_temp.try(stf, format('select record_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: staf boleh mencatat waste'; end if;
  r := pg_temp.try(vwr, format('select record_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: viewer boleh mencatat waste'; end if;
  r := pg_temp.try(vwr, format('select count(*) from waste_logs where business_id = %L', b)); if r <> 'ok' then raise exception 'GAGAL: viewer tidak bisa membaca waste: %', r; end if;

  -- 4. jalur langsung ditutup
  r := pg_temp.try(own, format('insert into waste_logs(business_id, product_id, qty, total_cost, reason, waste_date) values (%L, %L, 1, 0, ''rusak'', %L)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: INSERT langsung diterima'; end if;
  r := pg_temp.try(own, format('update waste_logs set total_cost = 0 where id = %L', w)); if r not like 'DITOLAK%' then raise exception 'GAGAL: UPDATE log diterima'; end if;
  r := pg_temp.try(own, format('delete from waste_logs where id = %L', w)); if r not like 'DITOLAK%' then raise exception 'GAGAL: DELETE log diterima'; end if;
  begin execute 'truncate waste_logs'; raise exception 'GAGAL: TRUNCATE waste_logs diterima'; exception when insufficient_privilege then null; end;

  -- 5. bendera direset setelah selesai
  perform pg_temp.try(own, format('select record_waste(%L, %L, 1, %L, ''tumpah'', null)', b, pid, d));
  if coalesce(current_setting('finora.stock_write', true), '') <> '' or coalesce(current_setting('finora.waste_write', true), '') <> '' then raise exception 'GAGAL: bendera tidak direset'; end if;

  -- 5b. permintaan waste dari staf: diajukan staf, diputuskan owner/admin/accountant
  perform stock_in(b, pid, 4, 1000, d, 'Pemasok uji', null, c);
  select stock_qty, stock_value into q0, v0 from products where id = pid; select count(*) into nw from waste_logs where business_id = b; select count(*) into nj from journal_entries where business_id = b;
  r := pg_temp.try(stf, format('select request_waste(%L, %L, 2, %L, ''gosong'', ''uji staf'')', b, pid, d)); if r <> 'ok' then raise exception 'GAGAL: staf tidak bisa mengajukan waste: %', r; end if;
  if (select stock_qty from products where id = pid) <> q0 or (select count(*) from waste_logs where business_id = b) <> nw or (select count(*) from journal_entries where business_id = b) <> nj then
    raise exception 'GAGAL: pengajuan staf sudah mengubah stok/jurnal'; end if;
  select id into rq from waste_requests where business_id = b and status = 'pending' limit 1;
  if rq is null then raise exception 'GAGAL: permintaan tidak tercatat'; end if;
  r := pg_temp.try(vwr, format('select request_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: viewer boleh mengajukan'; end if;
  r := pg_temp.try(stf, format('select request_waste(%L, %L, 99, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: pengajuan melebihi stok diterima'; end if;
  r := pg_temp.try(stf, format('select request_waste(%L, %L, 1, %L, ''karangan'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: alasan tak valid diterima'; end if;
  r := pg_temp.try(stf, format('select review_waste(%L, true, null)', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: staf boleh menyetujui'; end if;
  r := pg_temp.try(stf, format('update waste_requests set status = ''approved'' where id = %L', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: staf UPDATE langsung'; end if;
  r := pg_temp.try(own, format('update waste_requests set status = ''approved'' where id = %L', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: UPDATE langsung (owner) tanpa review diterima'; end if;
  r := pg_temp.try(stf, format('delete from waste_requests where id = %L', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: staf DELETE'; end if;
  r := pg_temp.try(stf, format('insert into waste_requests(business_id, product_id, qty, reason, waste_date, status) values (%L, %L, 1, ''rusak'', %L, ''approved'')', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: staf menyisipkan permintaan berstatus approved'; end if;
  r := pg_temp.try(own, format('select review_waste(%L, true, ''ok'')', rq)); if r <> 'ok' then raise exception 'GAGAL: owner gagal menyetujui: %', r; end if;
  if (select stock_qty from products where id = pid) <> q0 - 2 then raise exception 'GAGAL: stok tidak berkurang setelah persetujuan'; end if;
  if (select count(*) from waste_logs where business_id = b) <> nw + 1 or (select count(*) from journal_entries where business_id = b) <> nj + 1 then raise exception 'GAGAL: log/jurnal waste tidak tercipta tepat satu'; end if;
  if not exists (select 1 from waste_requests where id = rq and status = 'approved' and reviewed_by = own and waste_log_id is not null) then raise exception 'GAGAL: status permintaan tidak benar'; end if;
  r := pg_temp.try(own, format('select review_waste(%L, true, null)', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: review ulang diterima'; end if;
  if (select count(*) from waste_logs where business_id = b) <> nw + 1 then raise exception 'GAGAL: review ulang menggandakan waste'; end if;
  -- tolak: stok tetap
  perform pg_temp.try(stf, format('select request_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d));
  select id into rq from waste_requests where business_id = b and status = 'pending' limit 1;
  select stock_qty into q0 from products where id = pid; select count(*) into nw from waste_logs where business_id = b;
  r := pg_temp.try(own, format('select review_waste(%L, false, ''tidak perlu'')', rq)); if r <> 'ok' then raise exception 'GAGAL: tolak: %', r; end if;
  if (select stock_qty from products where id = pid) <> q0 or (select count(*) from waste_logs where business_id = b) <> nw or not exists (select 1 from waste_requests where id = rq and status = 'rejected') then raise exception 'GAGAL: penolakan mengubah stok/log'; end if;
  if coalesce(current_setting('finora.waste_review', true), '') <> '' then raise exception 'GAGAL: finora.waste_review tidak direset'; end if;

  -- 6. periode terkunci menolak waste tanpa efek sebagian
  perform set_config('finora.period_write', '1', true);
  update business_settings set locked_until = d where business_id = b; perform set_config('finora.period_write', '', true);
  select stock_qty into q0 from products where id = pid; select count(*) into nw from waste_logs where business_id = b;
  r := pg_temp.try(own, format('select record_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d)); if r not like 'DITOLAK%' then raise exception 'GAGAL: waste pada periode terkunci diterima'; end if;
  if (select stock_qty from products where id = pid) <> q0 or (select count(*) from waste_logs where business_id = b) <> nw then raise exception 'GAGAL: efek sebagian pada periode terkunci'; end if;

  perform pg_temp.try(stf, format('select request_waste(%L, %L, 1, %L, ''rusak'', null)', b, pid, d - 1));
  select id into rq from waste_requests where business_id = b and status = 'pending' and waste_date = d - 1 limit 1;
  r := pg_temp.try(own, format('select review_waste(%L, true, null)', rq)); if r not like 'DITOLAK%' then raise exception 'GAGAL: persetujuan pada periode terkunci diterima'; end if;
  if not exists (select 1 from waste_requests where id = rq and status = 'pending') or (select stock_qty from products where id = pid) <> q0 then raise exception 'GAGAL: persetujuan gagal mengubah status/stok sebagian'; end if;

  raise exception 'ROLLBACK_OK waste: jurnal seimbang (Dr 6-1700 / Cr 1-1400), stok & pergerakan konsisten, input buruk tanpa efek sebagian, staf/viewer ditolak, staf mengajukan & owner/admin/accountant memutuskan, log tak dapat diubah, periode terkunci dihormati';
end $$;
rollback;
