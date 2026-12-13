-- 0019: tanggal Jakarta + pembalikan jurnal yang aman + Batalkan faktur.
-- Latar belakang (temuan 13 Des 2026):
--  1) reverse_journal_entry memakai CURRENT_DATE (UTC). Antara 00.00-07.00 WIB tanggal UTC masih kemarin, sehingga jurnal pembalik
--     bertanggal SEBELUM jurnal aslinya dan laporan harian bergeser.
--  2) Tombol "Balik" di halaman Jurnal hanya membalik satu jurnal. Pembayaran, jurnal HPP, pergerakan stok dan status faktur tidak ikut,
--     sehingga Piutang Usaha menjadi negatif dan stok tidak kembali. Perbaikan: jurnal yang terhubung ke faktur/pembayaran/stok
--     tidak boleh dibalik sendirian; gunakan void_invoice() yang membalik semuanya dalam satu transaksi.
-- Tidak mengubah data yang ada. Koreksi data dilakukan terpisah (0020).

create or replace function jakarta_today() returns date language sql stable set search_path = public as $$
  select (now() at time zone 'Asia/Jakarta')::date $$;

alter table invoices add column if not exists void_reason text;
alter table invoices add column if not exists voided_at timestamptz;
alter table invoices add column if not exists voided_by uuid references auth.users(id);

-- Kolom pembatalan hanya boleh diisi lewat fungsi transaksi (bendera finora.fin_write), seperti kolom nilai faktur.
create or replace function guard_invoice_void_cols() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('finora.fin_write', true), '') = '1' then return new; end if;
  if tg_op = 'INSERT' then
    if new.void_reason is not null or new.voided_at is not null or new.voided_by is not null then raise exception 'Status pembatalan hanya dapat diisi lewat fungsi Batalkan faktur'; end if;
  elsif new.void_reason is distinct from old.void_reason or new.voided_at is distinct from old.voided_at or new.voided_by is distinct from old.voided_by then
    raise exception 'Status pembatalan hanya dapat diubah lewat fungsi Batalkan faktur';
  end if;
  return new;
end $$;
drop trigger if exists invoices_void_guard on invoices;
create trigger invoices_void_guard before insert or update on invoices for each row execute function guard_invoice_void_cols();

-- Pembalikan jurnal: tanggal default = hari ini WIB dan tidak pernah lebih awal dari jurnal asli.
-- Jurnal yang terhubung ke faktur/pembayaran/stok ditolak kecuali dipanggil dari void_invoice (bendera finora.void_write).
drop function if exists reverse_journal_entry(uuid, date);
create function reverse_journal_entry(p_entry uuid, p_date date default null)
returns uuid language plpgsql security invoker set search_path = public as $$
declare e journal_entries; rid uuid; num text; d date;
begin
  select * into e from journal_entries where id = p_entry;
  if not found then raise exception 'Jurnal tidak ditemukan'; end if;
  if e.status <> 'posted' then raise exception 'Hanya jurnal posted yang dapat dibalik'; end if;
  if coalesce(current_setting('finora.void_write', true), '') <> '1' then
    if exists (select 1 from invoices where journal_entry_id = e.id)
       or exists (select 1 from payments where journal_entry_id = e.id)
       or exists (select 1 from inventory_movements where journal_entry_id = e.id) then
      raise exception 'Jurnal ini terhubung dengan faktur, pembayaran, atau stok sehingga tidak boleh dibalik sendirian. Untuk faktur gunakan "Batalkan faktur" (buka faktur lalu pilih Batalkan); untuk penyesuaian stok lakukan penyesuaian baru.';
    end if;
  end if;
  d := greatest(coalesce(p_date, jakarta_today()), e.entry_date);
  num := 'REV-' || e.number;
  insert into journal_entries(business_id, number, entry_date, description, kind, status, reverses_id, created_by)
    values (e.business_id, num, d, 'Pembalikan ' || e.number || ': ' || e.description, 'reversal', 'draft', e.id, auth.uid())
    returning id into rid;
  insert into journal_lines(business_id, entry_id, account_id, debit, credit, memo)
    select business_id, rid, account_id, credit, debit, memo from journal_lines where entry_id = e.id;
  update journal_entries set status = 'posted' where id = rid;
  update journal_entries set status = 'reversed' where id = e.id;
  return rid;
end $$;

-- Batalkan faktur: membalik jurnal faktur, pembayaran, dan HPP yang masih aktif, mengembalikan stok, dan menandai faktur dibatalkan.
-- Atomik (satu transaksi). Jurnal yang sudah dibalik sebelumnya dilewati. Pembelian yang stoknya sudah terpakai ditolak.
create or replace function void_invoice(p_invoice uuid, p_reason text, p_date date default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  inv invoices; rsn text := nullif(btrim(coalesce(p_reason, '')), ''); d date; eid uuid; est journal_status; rid uuid;
  ids uuid[]; mv inventory_movements; pr products; n_rev int := 0; n_skip int := 0; n_stock int := 0;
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

  foreach eid in array coalesce(ids, '{}'::uuid[]) loop
    select status into est from journal_entries where id = eid;
    if est = 'posted' then perform reverse_journal_entry(eid, d); n_rev := n_rev + 1; else n_skip := n_skip + 1; end if;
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

-- Fungsi rekonsiliasi bank (0018) memakai tanggal Jakarta, bukan CURRENT_DATE (UTC).
create or replace function import_statement_lines(p_business uuid, p_cash uuid, p_lines jsonb)
returns integer language plpgsql security invoker set search_path = public as $$
declare it jsonb; n integer := 0; v_date date; v_desc text; v_amt numeric; v_ref text;
begin
  perform bank_begin(p_business, p_cash);
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'Tidak ada mutasi untuk diimpor'; end if;
  if jsonb_array_length(p_lines) > 500 then raise exception 'Maksimum 500 mutasi per impor'; end if;
  for it in select * from jsonb_array_elements(p_lines) loop
    begin v_date := (it->>'date')::date; exception when others then raise exception 'Tanggal tidak valid: %', it->>'date'; end;
    v_desc := btrim(coalesce(it->>'description',''));
    begin v_amt := (it->>'amount')::numeric; exception when others then raise exception 'Jumlah tidak valid: %', it->>'amount'; end;
    v_ref := nullif(btrim(coalesce(it->>'reference','')), '');
    if v_desc = '' then raise exception 'Keterangan mutasi wajib diisi'; end if;
    if length(v_desc) > 200 then v_desc := left(v_desc, 200); end if;
    if v_ref is not null and length(v_ref) > 80 then v_ref := left(v_ref, 80); end if;
    if v_amt is null or v_amt = 0 or abs(v_amt) >= 1e13 then raise exception 'Jumlah mutasi tidak valid'; end if;
    if v_date < date '2000-01-01' or v_date > jakarta_today() + 1 then raise exception 'Tanggal mutasi di luar batas wajar: %', v_date; end if;
    insert into bank_statement_lines(business_id, cash_account_id, line_date, description, reference, amount, created_by)
      values (p_business, p_cash, v_date, v_desc, v_ref, round(v_amt, 2), auth.uid());
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function complete_reconciliation(p_business uuid, p_cash uuid, p_date date, p_statement_balance numeric, p_notes text default null)
returns uuid language plpgsql security invoker set search_path = public as $$
declare pv record; rid uuid; last_d date; note_t text := nullif(btrim(coalesce(p_notes,'')), '');
begin
  perform bank_begin(p_business, p_cash);
  if p_date is null or p_date > jakarta_today() then raise exception 'Tanggal rekonsiliasi tidak boleh di masa depan'; end if;
  if p_statement_balance is null or abs(p_statement_balance) >= 1e13 then raise exception 'Saldo rekening koran tidak valid'; end if;
  select max(statement_date) into last_d from bank_reconciliations where business_id = p_business and cash_account_id = p_cash;
  if last_d is not null and p_date <= last_d then raise exception 'Tanggal harus setelah rekonsiliasi terakhir (%)', last_d; end if;
  select * into pv from bank_recon_preview(p_business, p_cash, p_date, round(p_statement_balance, 2));
  if pv.residual <> 0 and note_t is null then
    raise exception 'Masih ada selisih % yang belum terjelaskan. Periksa mutasi yang belum diimpor atau dicocokkan, atau beri catatan.', pv.residual;
  end if;
  insert into bank_reconciliations(business_id, cash_account_id, statement_date, statement_balance, ledger_balance, bank_only, book_only, difference, notes, completed_by)
    values (p_business, p_cash, p_date, round(p_statement_balance, 2), pv.ledger_balance, pv.bank_only, pv.book_only, pv.residual, note_t, auth.uid())
    returning id into rid;
  update bank_statement_lines set reconciliation_id = rid
    where business_id = p_business and cash_account_id = p_cash and matched_line_id is not null and reconciliation_id is null and line_date <= p_date;
  return rid;
end $$;

revoke all on function jakarta_today(), reverse_journal_entry(uuid, date), void_invoice(uuid, text, date), guard_invoice_void_cols() from public, anon;
grant execute on function jakarta_today(), reverse_journal_entry(uuid, date), void_invoice(uuid, text, date) to authenticated;
