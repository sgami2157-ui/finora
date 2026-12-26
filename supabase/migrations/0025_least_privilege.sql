-- 0025: hak akses minimal (Phase 0 Final Review, Task 1)
-- BELUM diterapkan ke produksi. Butuh persetujuan pemilik (lihat docs/SECURITY.md, keputusan S-5, S-6, S-10, opname).
-- Bergantung pada: 0010 (bendera fin_write), 0015 (periode), 0023 (penjaga pergerakan stok), 0024 (hak tabel/fungsi).
--
-- Isi:
--  A. S-6  Jurnal manual: hanya owner/admin/accountant. Staf tidak dapat membuat, mengubah, memposting, atau menandai-dibalik jurnal.
--          Jurnal otomatis dari transaksi sah staf (penjualan, faktur, pembayaran, transfer) tetap jalan lewat bendera konteks
--          transaksi-lokal `finora.journal_ctx`, yang hanya diset oleh fungsi-fungsi itu dan dikonsumsi (direset) oleh create_journal_entry.
--  B. S-5  Bagan akun: INSERT/UPDATE hanya owner/admin/accountant (DELETE sudah demikian). create_cash_account ikut dibatasi.
--  C. S-10 business_settings.locked_until hanya berubah lewat close_month / close_year / reopen_period (bendera `finora.period_write`).
--          UPDATE/DELETE/INSERT langsung ditolak untuk semua pengguna login, termasuk owner dan admin.
--  D. Opname: adjust_stock hanya owner/admin/accountant. Staf mengajukan permintaan (stock_adjustment_requests) lewat
--          request_stock_adjustment; penyesuaian diposting hanya lewat review_stock_adjustment (accountant ke atas).
-- Semua perubahan memakai CREATE OR REPLACE / objek baru; tidak ada data lama yang diubah.

---------------------------------------------------------------- A. jurnal
create or replace function journal_role_ok(p_business uuid) returns boolean
language sql stable set search_path = public as $$
  select coalesce(current_setting('finora.journal_ctx', true), '') = '1'
      or auth.uid() is null                       -- tanpa JWT pengguna (service role / migrasi), bukan klien
      or is_member(p_business, array['owner','admin','accountant']::member_role[]);
$$;
revoke all on function journal_role_ok(uuid) from public, anon;
grant execute on function journal_role_ok(uuid) to authenticated;

create or replace function guard_journal_insert() returns trigger language plpgsql set search_path = public as $$
begin
  if new.status <> 'draft' then raise exception 'Jurnal baru harus berstatus draft; gunakan post_journal_entry()'; end if;
  if not journal_role_ok(new.business_id) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat membuat jurnal manual'; end if;
  return new;
end $$;

create or replace function guard_journal_entry() returns trigger language plpgsql set search_path = public as $$
declare d numeric; c numeric; lock_date date; n int;
begin
  if tg_op = 'DELETE' then
    if old.status <> 'draft' then raise exception 'Jurnal % sudah diposting dan tidak boleh dihapus', old.number; end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    if not journal_role_ok(old.business_id) then
      raise exception 'Hanya pemilik, admin, atau akuntan yang dapat mengubah, memposting, atau membalik jurnal'; end if;
    if old.status = 'posted' and new.status = 'reversed' then
      -- satu-satunya perubahan yang diizinkan: menandai telah dibalik
      if (new.number, new.entry_date, new.description, new.business_id) is distinct from (old.number, old.entry_date, old.description, old.business_id) then
        raise exception 'Jurnal posted tidak boleh diubah'; end if;
      return new;
    elsif old.status <> 'draft' then
      raise exception 'Jurnal % berstatus % dan tidak boleh diubah; gunakan pembalikan', old.number, old.status;
    end if;
  end if;
  if new.status = 'posted' then
    select * into d, c from journal_totals(new.id);
    select count(*) into n from journal_lines where entry_id = new.id;
    if n < 2 then raise exception 'Jurnal minimal dua baris'; end if;
    if d <> c then raise exception 'Jurnal tidak seimbang: debit % <> kredit %', d, c; end if;
    if d = 0 then raise exception 'Total jurnal tidak boleh nol'; end if;
    select locked_until into lock_date from business_settings where business_id = new.business_id;
    if lock_date is not null and new.entry_date <= lock_date then
      raise exception 'Periode sampai % sudah dikunci', lock_date; end if;
    new.posted_at = now();
  end if;
  return new;
end $$;

create or replace function guard_journal_lines() returns trigger language plpgsql set search_path = public as $$
declare st journal_status; eid uuid; bid uuid;
begin
  eid := case when tg_op = 'DELETE' then old.entry_id else new.entry_id end;
  bid := case when tg_op = 'DELETE' then old.business_id else new.business_id end;
  select status into st from journal_entries where id = eid;
  if st is not null and st <> 'draft' then
    raise exception 'Baris jurnal pada jurnal yang sudah diposting tidak boleh diubah';
  end if;
  if not journal_role_ok(bid) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat mengubah baris jurnal'; end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

-- create_journal_entry: pesan galat jelas di muka, dan mengonsumsi bendera konteks setelah jurnal selesai dibuat/diposting.
create or replace function create_journal_entry(p_business uuid, p_number text, p_date date, p_description text, p_kind text, p_lines jsonb, p_post boolean default true)
returns uuid language plpgsql set search_path = public as $$
declare eid uuid; l jsonb;
begin
  if not journal_role_ok(p_business) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat membuat jurnal manual'; end if;
  insert into journal_entries(business_id, number, entry_date, description, kind, created_by)
    values (p_business, p_number, p_date, p_description, coalesce(p_kind,'general'), auth.uid())
    returning id into eid;
  for l in select * from jsonb_array_elements(p_lines) loop
    insert into journal_lines(business_id, entry_id, account_id, debit, credit, memo)
    values (p_business, eid, (l->>'account_id')::uuid,
            coalesce((l->>'debit')::numeric,0), coalesce((l->>'credit')::numeric,0), l->>'memo');
  end loop;
  if p_post then perform post_journal_entry(eid); end if;
  perform set_config('finora.journal_ctx', '', true);   -- konteks sistem hanya berlaku untuk SATU jurnal
  return eid;
end $$;

-- Fungsi transaksi yang boleh dipakai staf menandai konteks sistem tepat sebelum membuat jurnal otomatisnya.
-- create_invoice: konteks jurnal sistem ditandai sebelum 1 pemanggilan create_journal_entry
CREATE OR REPLACE FUNCTION public.create_invoice(p_business uuid, p_type invoice_type, p_date date, p_due date, p_party_name text, p_subtotal numeric, p_discount numeric, p_account uuid, p_notes text, p_pay_cash uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  ar uuid; ap uuid; rev uuid; disc uuid; target uuid; tcode text; ttype account_type;
  party uuid; pname text; v_total numeric; v_disc numeric; jid uuid; iid uuid; num text; prefix text; lines jsonb; descr text;
begin
  perform set_config('finora.fin_write', '1', true); -- izinkan penjaga faktur/pembayaran untuk transaksi sah ini
  v_disc := coalesce(p_discount, 0);
  if p_subtotal is null or p_subtotal <= 0 then raise exception 'Nominal harus lebih dari nol'; end if;
  if v_disc < 0 or v_disc >= p_subtotal then raise exception 'Diskon harus di antara nol dan kurang dari subtotal'; end if;
  if p_due is not null and p_due < p_date then raise exception 'Jatuh tempo tidak boleh sebelum tanggal transaksi'; end if;
  v_total := p_subtotal - v_disc;
  pname := nullif(trim(coalesce(p_party_name, '')), '');

  select id into ar   from accounts where business_id = p_business and code = '1-1300';
  select id into ap   from accounts where business_id = p_business and code = '2-1100';
  select id into rev  from accounts where business_id = p_business and code = '4-1100';
  select id into disc from accounts where business_id = p_business and code = '4-1200';
  if ar is null or ap is null or rev is null or disc is null then raise exception 'Bagan akun standar tidak lengkap'; end if;

  prefix := case p_type when 'sale' then 'INV' when 'purchase' then 'PUR' else 'EXP' end;
  num := prefix || '-' || to_char(p_date, 'YYYYMM') || '-' || upper(substr(gen_random_uuid()::text, 1, 6));

  if p_type = 'sale' then
    if pname is not null then
      select id into party from customers where business_id = p_business and lower(name) = lower(pname) and deleted_at is null limit 1;
      if party is null then insert into customers(business_id, name) values (p_business, pname) returning id into party; end if;
    end if;
    lines := jsonb_build_array(
      jsonb_build_object('account_id', ar, 'debit', v_total, 'credit', 0),
      jsonb_build_object('account_id', rev, 'debit', 0, 'credit', p_subtotal));
    if v_disc > 0 then
      lines := lines || jsonb_build_array(jsonb_build_object('account_id', disc, 'debit', v_disc, 'credit', 0));
    end if;
    descr := 'Penjualan ' || num || coalesce(' - ' || pname, '');
  else
    if pname is not null then
      select id into party from suppliers where business_id = p_business and lower(name) = lower(pname) and deleted_at is null limit 1;
      if party is null then insert into suppliers(business_id, name) values (p_business, pname) returning id into party; end if;
    end if;
    if p_account is null then
      if p_type = 'purchase' then
        select id into target from accounts where business_id = p_business and code = '1-1400';
      else
        raise exception 'Pilih akun beban';
      end if;
    else
      target := p_account;
    end if;
    select code, type into tcode, ttype from accounts where id = target and business_id = p_business and is_active;
    if tcode is null then raise exception 'Akun tujuan tidak valid'; end if;
    if p_type = 'purchase' and (ttype <> 'asset' or tcode like '1-11%' or tcode like '1-12%' or tcode = '1-1300') then
      raise exception 'Pembelian harus dicatat ke akun persediaan/aset (bukan kas, bank, atau piutang)'; end if;
    if p_type = 'expense' and ttype not in ('expense', 'cogs') then raise exception 'Biaya harus dicatat ke akun beban'; end if;
    lines := jsonb_build_array(
      jsonb_build_object('account_id', target, 'debit', v_total, 'credit', 0),
      jsonb_build_object('account_id', ap, 'debit', 0, 'credit', v_total));
    descr := case p_type when 'purchase' then 'Pembelian ' else 'Biaya ' end || num || coalesce(' - ' || pname, '');
  end if;

  perform set_config('finora.journal_ctx', '1', true); -- konteks transaksi sistem: jurnal otomatis dari transaksi sah (dikonsumsi create_journal_entry)
  jid := create_journal_entry(p_business, 'JU-' || num, p_date, descr,
           case p_type when 'sale' then 'sale' when 'purchase' then 'purchase' else 'general' end, lines, true);

  insert into invoices(business_id, type, number, issue_date, due_date, customer_id, supplier_id,
                       subtotal, discount, total, paid, category, notes, journal_entry_id, created_by)
    values (p_business, p_type, num, p_date, p_due,
            case when p_type = 'sale' then party end, case when p_type <> 'sale' then party end,
            p_subtotal, v_disc, v_total, 0, tcode, nullif(trim(coalesce(p_notes, '')), ''), jid, auth.uid())
    returning id into iid;

  if p_pay_cash is not null then
    perform record_payment(iid, p_pay_cash, v_total, p_date);
  end if;
  return iid;
end $function$;

-- record_payment: konteks jurnal sistem ditandai sebelum 2 pemanggilan create_journal_entry
CREATE OR REPLACE FUNCTION public.record_payment(p_invoice uuid, p_cash_account uuid, p_amount numeric, p_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare inv invoices; ca cash_accounts; ar uuid; ap uuid; jid uuid; pid uuid; num text;
begin
  perform set_config('finora.fin_write', '1', true); -- izinkan penjaga faktur/pembayaran untuk transaksi sah ini
  select * into inv from invoices where id = p_invoice for update;
  if not found then raise exception 'Invoice tidak ditemukan'; end if;
  if p_amount <= 0 then raise exception 'Nominal harus positif'; end if;
  if inv.paid + p_amount > inv.total then raise exception 'Pembayaran melebihi sisa tagihan'; end if;
  select * into ca from cash_accounts where id = p_cash_account and business_id = inv.business_id;
  if not found then raise exception 'Rekening kas/bank tidak valid'; end if;
  select id into ar from accounts where business_id = inv.business_id and code = '1-1300';
  select id into ap from accounts where business_id = inv.business_id and code = '2-1100';
  num := 'PAY-' || to_char(p_date,'YYYYMMDD') || '-' || substr(gen_random_uuid()::text,1,6);
  if inv.type = 'sale' then
  perform set_config('finora.journal_ctx', '1', true); -- konteks transaksi sistem: jurnal otomatis dari transaksi sah (dikonsumsi create_journal_entry)
    jid := create_journal_entry(inv.business_id, num, p_date, 'Penerimaan piutang ' || inv.number, 'cash_in',
      jsonb_build_array(jsonb_build_object('account_id', ca.account_id, 'debit', p_amount, 'credit', 0),
                        jsonb_build_object('account_id', ar, 'debit', 0, 'credit', p_amount)));
  else
  perform set_config('finora.journal_ctx', '1', true); -- konteks transaksi sistem: jurnal otomatis dari transaksi sah (dikonsumsi create_journal_entry)
    jid := create_journal_entry(inv.business_id, num, p_date, 'Pembayaran utang ' || inv.number, 'cash_out',
      jsonb_build_array(jsonb_build_object('account_id', ap, 'debit', p_amount, 'credit', 0),
                        jsonb_build_object('account_id', ca.account_id, 'debit', 0, 'credit', p_amount)));
  end if;
  insert into payments(business_id, invoice_id, cash_account_id, amount, paid_on, journal_entry_id, created_by)
    values (inv.business_id, inv.id, ca.id, p_amount, p_date, jid, auth.uid()) returning id into pid;
  update invoices set paid = paid + p_amount where id = inv.id;
  return pid;
end $function$;

-- record_transfer: konteks jurnal sistem ditandai sebelum 1 pemanggilan create_journal_entry
CREATE OR REPLACE FUNCTION public.record_transfer(p_business uuid, p_from uuid, p_to uuid, p_amount numeric, p_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare a_from uuid; a_to uuid;
begin
  if p_from = p_to then raise exception 'Rekening asal dan tujuan harus berbeda'; end if;
  select account_id into a_from from cash_accounts where id = p_from and business_id = p_business;
  select account_id into a_to from cash_accounts where id = p_to and business_id = p_business;
  if a_from is null or a_to is null then raise exception 'Rekening tidak valid'; end if;
  perform set_config('finora.journal_ctx', '1', true); -- konteks transaksi sistem: jurnal otomatis dari transaksi sah (dikonsumsi create_journal_entry)
  return create_journal_entry(p_business, 'TF-' || to_char(p_date,'YYYYMMDD') || '-' || substr(gen_random_uuid()::text,1,6),
    p_date, 'Transfer antar rekening', 'transfer',
    jsonb_build_array(jsonb_build_object('account_id', a_to, 'debit', p_amount, 'credit', 0),
                      jsonb_build_object('account_id', a_from, 'debit', 0, 'credit', p_amount)));
end $function$;

-- create_sale: konteks jurnal sistem ditandai sebelum 1 pemanggilan create_journal_entry
CREATE OR REPLACE FUNCTION public.create_sale(p_business uuid, p_date date, p_due date, p_party text, p_items jsonb, p_discount numeric, p_notes text, p_pay_cash uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  it jsonb; pr products; q numeric; price numeric; cogs numeric; subtotal numeric := 0; total_cogs numeric := 0;
  iid uuid; jid uuid; num text; hpp uuid; inv uuid; mov uuid; mov_ids uuid[] := '{}';
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Pilih minimal satu produk'; end if;
  if jsonb_array_length(p_items) > 100 then raise exception 'Maksimal 100 baris produk per penjualan'; end if;
  select id into hpp from accounts where business_id = p_business and code = '5-1100';
  select id into inv from accounts where business_id = p_business and code = '1-1400';
  if hpp is null or inv is null then raise exception 'Bagan akun standar tidak lengkap'; end if;

  perform set_config('finora.stock_write', '1', true);
  for it in select * from jsonb_array_elements(p_items) loop
    q := (it->>'qty')::numeric; price := (it->>'unit_price')::numeric;
    if q is null or q <= 0 then raise exception 'Jumlah produk harus lebih dari nol'; end if;
    if price is null or price <= 0 then raise exception 'Harga jual harus lebih dari nol'; end if;
    select * into pr from products where id = (it->>'product_id')::uuid and business_id = p_business and deleted_at is null for update;
    if not found then raise exception 'Produk tidak ditemukan'; end if;
    if q > pr.stock_qty then raise exception 'Stok % tidak cukup (tersisa %)', pr.name, pr.stock_qty; end if;
    cogs := case when q = pr.stock_qty then pr.stock_value else round(q * pr.stock_value / pr.stock_qty, 2) end;
    update products set stock_qty = stock_qty - q, stock_value = stock_value - cogs, updated_at = now() where id = pr.id;
    insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, created_by)
      values (p_business, pr.id, 'out', q, round(cogs / q, 4), cogs, p_date, auth.uid()) returning id into mov;
    mov_ids := mov_ids || mov;
    subtotal := subtotal + round(q * price, 2);
    total_cogs := total_cogs + cogs;
  end loop;
  perform set_config('finora.stock_write', '', true);

  iid := create_invoice(p_business, 'sale', p_date, p_due, p_party, subtotal, coalesce(p_discount, 0), null, p_notes, p_pay_cash);
  select number into num from invoices where id = iid;
  if total_cogs > 0 then
  perform set_config('finora.journal_ctx', '1', true); -- konteks transaksi sistem: jurnal otomatis dari transaksi sah (dikonsumsi create_journal_entry)
    jid := create_journal_entry(p_business, 'HPP-' || num, p_date, 'HPP ' || num, 'general',
      jsonb_build_array(jsonb_build_object('account_id', hpp, 'debit', total_cogs, 'credit', 0),
                        jsonb_build_object('account_id', inv, 'debit', 0, 'credit', total_cogs)), true);
  end if;
  perform set_config('finora.stock_write', '1', true);
  update inventory_movements set invoice_id = iid, journal_entry_id = jid where id = any(mov_ids);
  perform set_config('finora.stock_write', '', true);
  return iid;
end $function$;


-- Fungsi periode: bendera finora.period_write hanya aktif di dalam fungsi resmi (owner/admin untuk close, owner untuk reopen)
-- close_month
CREATE OR REPLACE FUNCTION public.close_month(p_business uuid, p_month date)
 RETURNS date
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare m_start date; m_end date; lk date; td numeric; tc numeric; today date := (now() at time zone 'Asia/Jakarta')::date; found_s boolean;
begin
  perform set_config('finora.period_write', '1', true); -- jendela tulis locked_until: hanya fungsi periode resmi ini
  if not is_member(p_business, array['owner','admin']::member_role[]) then raise exception 'Hanya pemilik atau admin yang dapat menutup periode'; end if;
  if p_month is null then raise exception 'Bulan wajib dipilih'; end if;
  m_start := date_trunc('month', p_month)::date;
  m_end := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
  if m_end >= today then raise exception 'Bulan % belum selesai, belum bisa ditutup', to_char(m_start, 'MM-YYYY'); end if;
  select locked_until, true into lk, found_s from business_settings where business_id = p_business for update;
  if found_s is not true then raise exception 'Pengaturan usaha tidak ditemukan'; end if;
  if lk is not null and m_end <= lk then raise exception 'Periode sampai % sudah dikunci', to_char(lk, 'DD-MM-YYYY'); end if;
  select coalesce(sum(l.debit),0), coalesce(sum(l.credit),0) into td, tc
    from journal_lines l join journal_entries e on e.id = l.entry_id
    where e.business_id = p_business and e.status in ('posted','reversed') and e.entry_date <= m_end;
  if td <> tc then raise exception 'Pembukuan sampai % belum seimbang (debit % <> kredit %); periksa jurnal dahulu', to_char(m_end, 'DD-MM-YYYY'), td, tc; end if;
  if exists (select 1 from journal_entries where business_id = p_business and status = 'draft' and entry_date <= m_end) then
    raise exception 'Masih ada jurnal draft pada atau sebelum % ; selesaikan dahulu', to_char(m_end, 'DD-MM-YYYY'); end if;
  update business_settings set locked_until = m_end, updated_at = now() where business_id = p_business;
  insert into period_closings(business_id, action, locked_until, net_income) values (p_business, 'close_month', m_end, pnl_net(p_business, m_start, m_end));
  perform set_config('finora.period_write', '', true);
  return m_end;
end $function$;

-- close_year
CREATE OR REPLACE FUNCTION public.close_year(p_business uuid, p_year integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare y_start date; y_end date; today date := (now() at time zone 'Asia/Jakarta')::date; lk date; prior numeric;
        re uuid; r record; lines jsonb := '[]'::jsonb; dsum numeric := 0; csum numeric := 0; diff numeric; eid uuid; found_s boolean;
begin
  perform set_config('finora.period_write', '1', true); -- jendela tulis locked_until: hanya fungsi periode resmi ini
  if not is_member(p_business, array['owner','admin']::member_role[]) then raise exception 'Hanya pemilik atau admin yang dapat menutup tahun'; end if;
  if p_year is null or p_year < 2000 or p_year > 2100 then raise exception 'Tahun tidak valid'; end if;
  y_start := make_date(p_year, 1, 1); y_end := make_date(p_year, 12, 31);
  if y_end >= today then raise exception 'Tahun % belum berakhir', p_year; end if;
  if exists (select 1 from journal_entries where business_id = p_business and kind = 'closing' and status = 'posted' and reverses_id is null and entry_date = y_end) then
    raise exception 'Tahun % sudah ditutup', p_year; end if;
  if exists (select 1 from journal_entries where business_id = p_business and kind = 'closing' and status = 'posted' and reverses_id is null and entry_date > y_end) then
    raise exception 'Tahun setelah % sudah ditutup; buka kembali tahun tersebut lebih dulu', p_year; end if;
  select coalesce(sum(abs(s.bal)), 0) into prior from (
    select sum(l.credit - l.debit) bal from journal_lines l join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id
    where e.business_id = p_business and e.status in ('posted','reversed') and e.entry_date < y_start and a.type in ('revenue','cogs','expense') group by a.id) s;
  if prior <> 0 then raise exception 'Tutup tahun-tahun sebelumnya terlebih dahulu (urut dari yang paling lama)'; end if;
  select id into re from accounts where business_id = p_business and code = '3-1300';
  if re is null then raise exception 'Akun Laba Ditahan tidak ditemukan'; end if;

  for r in
    select a.id, sum(l.credit - l.debit) as net
    from journal_lines l join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id
    where e.business_id = p_business and e.status in ('posted','reversed') and e.kind <> 'closing'
      and e.entry_date between y_start and y_end and (a.type in ('revenue','cogs','expense') or a.code = '3-1200')
    group by a.id having sum(l.credit - l.debit) <> 0
  loop
    if r.net > 0 then lines := lines || jsonb_build_object('account_id', r.id, 'debit', r.net, 'credit', 0); dsum := dsum + r.net;
    else lines := lines || jsonb_build_object('account_id', r.id, 'debit', 0, 'credit', -r.net); csum := csum - r.net; end if;
  end loop;
  diff := dsum - csum;
  if diff > 0 then lines := lines || jsonb_build_object('account_id', re, 'debit', 0, 'credit', diff);
  elsif diff < 0 then lines := lines || jsonb_build_object('account_id', re, 'debit', -diff, 'credit', 0); end if;

  select locked_until, true into lk, found_s from business_settings where business_id = p_business for update;
  if found_s is not true then raise exception 'Pengaturan usaha tidak ditemukan'; end if;
  if jsonb_array_length(lines) >= 2 then
    if lk is not null and lk >= y_end then update business_settings set locked_until = y_end - 1 where business_id = p_business; end if;  -- sementara, dalam transaksi ini
    eid := create_journal_entry(p_business, 'CL-' || p_year || '-' || upper(substr(gen_random_uuid()::text, 1, 4)), y_end,
      'Penutupan tahun ' || p_year || ': laba/rugi dan prive dipindahkan ke Laba Ditahan', 'closing', lines);
  end if;
  update business_settings set locked_until = greatest(coalesce(lk, y_end), y_end), updated_at = now() where business_id = p_business;
  insert into period_closings(business_id, action, locked_until, period_year, net_income, closing_entry_id)
    values (p_business, 'close_year', greatest(coalesce(lk, y_end), y_end), p_year, pnl_net(p_business, y_start, y_end), eid);
  perform set_config('finora.period_write', '', true);
  return eid;
end $function$;

-- reopen_period
CREATE OR REPLACE FUNCTION public.reopen_period(p_business uuid, p_to date, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare lk date; e journal_entries; rid uuid; found_s boolean;
begin
  perform set_config('finora.period_write', '1', true); -- jendela tulis locked_until: hanya fungsi periode resmi ini
  if not is_member(p_business, array['owner']::member_role[]) then raise exception 'Hanya pemilik yang dapat membuka kembali periode'; end if;
  if p_note is null or length(trim(p_note)) < 5 then raise exception 'Alasan pembukaan kembali wajib diisi (minimal 5 huruf)'; end if;
  select locked_until, true into lk, found_s from business_settings where business_id = p_business for update;
  if found_s is not true then raise exception 'Pengaturan usaha tidak ditemukan'; end if;
  if lk is null then raise exception 'Belum ada periode yang dikunci'; end if;
  if p_to is not null and p_to >= lk then raise exception 'Tanggal harus sebelum batas kunci saat ini (%)', to_char(lk, 'DD-MM-YYYY'); end if;
  update business_settings set locked_until = p_to, updated_at = now() where business_id = p_business;
  for e in select * from journal_entries where business_id = p_business and kind = 'closing' and status = 'posted' and reverses_id is null
             and (p_to is null or entry_date > p_to) order by entry_date desc loop
    insert into journal_entries(business_id, number, entry_date, description, kind, status, reverses_id, created_by)
      values (e.business_id, 'RCL-' || e.number, e.entry_date, 'Pembukaan kembali: batalkan ' || e.number, 'closing', 'draft', e.id, auth.uid()) returning id into rid;
    insert into journal_lines(business_id, entry_id, account_id, debit, credit, memo)
      select business_id, rid, account_id, credit, debit, memo from journal_lines where entry_id = e.id;
    update journal_entries set status = 'posted' where id = rid;
    update journal_entries set status = 'reversed' where id = e.id;
  end loop;
  insert into period_closings(business_id, action, locked_until, note) values (p_business, 'reopen', p_to, trim(p_note));
  perform set_config('finora.period_write', '', true);
end $function$;

---------------------------------------------------------------- B. bagan akun (S-5)
drop policy accounts_ins on accounts;
create policy accounts_ins on accounts for insert with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
drop policy accounts_upd on accounts;
create policy accounts_upd on accounts for update
  using (is_member(business_id, array['owner','admin','accountant']::member_role[]))
  with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));

create or replace function create_cash_account(p_business uuid, p_name text, p_kind cash_kind, p_bank_name text, p_account_number text, p_opening numeric, p_date date)
returns uuid language plpgsql set search_path = public as $$
declare parent_code text; parent uuid; seq int; new_code text; aid uuid; cid uuid; modal uuid;
begin
  if not is_member(p_business, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat menambah rekening kas/bank'; end if;
  if p_name is null or length(trim(p_name)) = 0 then raise exception 'Nama rekening wajib diisi'; end if;
  if coalesce(p_opening, 0) < 0 then raise exception 'Saldo awal tidak boleh negatif'; end if;
  parent_code := case when p_kind = 'cash' then '1-1100' else '1-1200' end;
  select id into parent from accounts where business_id = p_business and code = parent_code;
  if parent is null then raise exception 'Akun induk % tidak ditemukan', parent_code; end if;
  select coalesce(max(substr(code, 5)::int), 0) + 1 into seq from accounts where business_id = p_business and parent_id = parent;
  if seq > 99 then raise exception 'Jumlah rekening maksimum tercapai'; end if;
  new_code := substr(parent_code, 1, 4) || lpad(seq::text, 2, '0');
  insert into accounts(business_id, code, name, type, normal_balance, parent_id, is_cash, is_default)
    values (p_business, new_code, trim(p_name), 'asset', 'debit', parent, true, false) returning id into aid;
  insert into cash_accounts(business_id, account_id, name, kind, bank_name, account_number, opening_balance)
    values (p_business, aid, trim(p_name), p_kind, nullif(trim(p_bank_name), ''), nullif(trim(p_account_number), ''), coalesce(p_opening, 0))
    returning id into cid;
  if coalesce(p_opening, 0) > 0 then
    select id into modal from accounts where business_id = p_business and code = '3-1100';
    perform create_journal_entry(p_business, 'OB-' || new_code || '-' || upper(substr(gen_random_uuid()::text, 1, 4)), p_date,
      'Saldo awal ' || trim(p_name), 'general',
      jsonb_build_array(jsonb_build_object('account_id', aid, 'debit', p_opening, 'credit', 0),
                        jsonb_build_object('account_id', modal, 'debit', 0, 'credit', p_opening)));
  end if;
  return cid;
end $$;

---------------------------------------------------------------- C. penjaga locked_until (S-10)
create or replace function guard_business_settings_lock() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('finora.period_write', true), '') = '1' or auth.uid() is null then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'INSERT' then
    if new.locked_until is not null then
      raise exception 'locked_until hanya dapat diubah lewat close_month, close_year, atau reopen_period'; end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if new.locked_until is distinct from old.locked_until then
      raise exception 'locked_until hanya dapat diubah lewat close_month, close_year, atau reopen_period'; end if;
    return new;
  else
    raise exception 'Pengaturan usaha (termasuk kunci periode) tidak dapat dihapus langsung';
  end if;
end $$;
revoke all on function guard_business_settings_lock() from public, anon;
create trigger trg_business_settings_lock before insert or update or delete on business_settings
  for each row execute function guard_business_settings_lock();

---------------------------------------------------------------- D. opname / penyesuaian stok
create table stock_adjustment_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  product_id uuid not null references products(id),
  counted_qty numeric not null check (counted_qty >= 0),
  unit_cost numeric check (unit_cost is null or unit_cost > 0),
  count_date date not null,
  reason text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_by uuid default auth.uid(),
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now()
);
create index stock_adjustment_requests_biz_idx on stock_adjustment_requests(business_id, status, created_at desc);
alter table stock_adjustment_requests enable row level security;
create policy sar_sel on stock_adjustment_requests for select using (is_member(business_id));
create policy sar_ins on stock_adjustment_requests for insert
  with check (is_member(business_id, array['owner','admin','accountant','staff']::member_role[]) and status = 'pending' and reviewed_by is null);
create policy sar_upd on stock_adjustment_requests for update
  using (is_member(business_id, array['owner','admin','accountant']::member_role[]))
  with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
revoke all on stock_adjustment_requests from anon;
revoke delete on stock_adjustment_requests from authenticated;
create trigger trg_stock_adjustment_requests_audit after insert or update or delete on stock_adjustment_requests
  for each row execute function write_audit();

-- Permintaan hanya boleh berpindah pending -> approved/rejected; isi permintaan tidak dapat diubah.
create or replace function guard_stock_request() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    if coalesce(current_setting('finora.stock_review', true), '') <> '1' then
      raise exception 'Permintaan opname hanya dapat diproses lewat review_stock_adjustment'; end if;
    if old.status <> 'pending' then raise exception 'Permintaan sudah diproses dan tidak dapat diubah'; end if;
    if (new.business_id, new.product_id, new.counted_qty, new.unit_cost, new.count_date, new.reason, new.requested_by, new.created_at)
       is distinct from (old.business_id, old.product_id, old.counted_qty, old.unit_cost, old.count_date, old.reason, old.requested_by, old.created_at) then
      raise exception 'Isi permintaan tidak dapat diubah'; end if;
    if new.status not in ('approved','rejected') then raise exception 'Status tidak valid'; end if;
  end if;
  return new;
end $$;
revoke all on function guard_stock_request() from public, anon;
create trigger trg_stock_request_guard before update on stock_adjustment_requests for each row execute function guard_stock_request();

-- adjust_stock: hanya owner/admin/accountant (isi fungsi tidak berubah selain pemeriksaan peran).
create or replace function adjust_stock(p_business uuid, p_product uuid, p_new_qty numeric, p_unit_cost numeric, p_date date, p_reason text)
returns void language plpgsql set search_path = public as $$
declare pr products; diff numeric; val numeric; unit numeric; jid uuid; inv uuid; oth uuid; lines jsonb;
begin
  if not is_member(p_business, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat memposting penyesuaian stok; staf dapat mengajukan permintaan'; end if;
  if p_new_qty is null or p_new_qty < 0 then raise exception 'Jumlah stok tidak boleh negatif'; end if;
  select * into pr from products where id = p_product and business_id = p_business and deleted_at is null for update;
  if not found then raise exception 'Produk tidak ditemukan'; end if;
  diff := p_new_qty - pr.stock_qty;
  if diff = 0 then raise exception 'Jumlah sama dengan stok yang tercatat'; end if;
  select id into inv from accounts where business_id = p_business and code = '1-1400';
  select id into oth from accounts where business_id = p_business and code = '6-1900';
  if diff < 0 then
    val := case when p_new_qty = 0 then pr.stock_value else round(-diff * pr.stock_value / pr.stock_qty, 2) end;
    lines := jsonb_build_array(jsonb_build_object('account_id', oth, 'debit', val, 'credit', 0), jsonb_build_object('account_id', inv, 'debit', 0, 'credit', val));
  else
    unit := coalesce(p_unit_cost, case when pr.stock_qty > 0 then pr.stock_value / pr.stock_qty end);
    if unit is null or unit <= 0 then raise exception 'Isi harga per barang untuk penambahan stok'; end if;
    val := round(diff * unit, 2);
    lines := jsonb_build_array(jsonb_build_object('account_id', inv, 'debit', val, 'credit', 0), jsonb_build_object('account_id', oth, 'debit', 0, 'credit', val));
  end if;
  if val > 0 then
    jid := create_journal_entry(p_business, 'ADJ-' || to_char(p_date, 'YYYYMMDD') || '-' || upper(substr(gen_random_uuid()::text, 1, 6)), p_date,
      'Penyesuaian stok ' || pr.name || coalesce(' - ' || nullif(trim(p_reason), ''), ''), 'general', lines, true);
  end if;
  perform set_config('finora.stock_write', '1', true);
  update products set stock_qty = p_new_qty, stock_value = stock_value + case when diff < 0 then -val else val end, updated_at = now() where id = pr.id;
  insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, journal_entry_id, created_by)
    values (p_business, pr.id, 'adjustment', diff, round(val / abs(diff), 4), val, p_date, jid, auth.uid());
  perform set_config('finora.stock_write', '', true);
end $$;

create or replace function request_stock_adjustment(p_business uuid, p_product uuid, p_counted_qty numeric, p_unit_cost numeric, p_date date, p_reason text)
returns uuid language plpgsql set search_path = public as $$
declare rid uuid;
begin
  if not is_member(p_business, array['owner','admin','accountant','staff']::member_role[]) then
    raise exception 'Anda tidak berhak mengajukan penyesuaian stok'; end if;
  if p_counted_qty is null or p_counted_qty < 0 then raise exception 'Jumlah hasil hitung tidak boleh negatif'; end if;
  if p_date is null then raise exception 'Tanggal wajib diisi'; end if;
  perform 1 from products where id = p_product and business_id = p_business and deleted_at is null;
  if not found then raise exception 'Produk tidak ditemukan'; end if;
  insert into stock_adjustment_requests(business_id, product_id, counted_qty, unit_cost, count_date, reason)
    values (p_business, p_product, p_counted_qty, nullif(p_unit_cost, 0), p_date, nullif(trim(p_reason), '')) returning id into rid;
  return rid;
end $$;

-- Persetujuan: memposting penyesuaian lewat adjust_stock dalam SATU transaksi; bila gagal, status permintaan tidak berubah.
create or replace function review_stock_adjustment(p_request uuid, p_approve boolean, p_note text)
returns void language plpgsql set search_path = public as $$
declare r stock_adjustment_requests;
begin
  select * into r from stock_adjustment_requests where id = p_request for update;
  if not found then raise exception 'Permintaan tidak ditemukan'; end if;
  if not is_member(r.business_id, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat memproses permintaan'; end if;
  if r.status <> 'pending' then raise exception 'Permintaan sudah diproses'; end if;
  if p_approve then
    perform adjust_stock(r.business_id, r.product_id, r.counted_qty, r.unit_cost, r.count_date, coalesce(r.reason, 'Permintaan opname') );
  end if;
  perform set_config('finora.stock_review', '1', true);
  update stock_adjustment_requests
     set status = case when p_approve then 'approved' else 'rejected' end, reviewed_by = auth.uid(), reviewed_at = now(), review_note = nullif(trim(p_note), '')
   where id = p_request;
  perform set_config('finora.stock_review', '', true);
end $$;

revoke all on function request_stock_adjustment(uuid, uuid, numeric, numeric, date, text), review_stock_adjustment(uuid, boolean, text) from public, anon;
grant execute on function request_stock_adjustment(uuid, uuid, numeric, numeric, date, text), review_stock_adjustment(uuid, boolean, text) to authenticated;
