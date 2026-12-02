-- 0018: rekonsiliasi bank.
-- Mutasi rekening koran dicatat di bank_statement_lines (+ masuk, - keluar) dan dicocokkan satu-satu dengan baris jurnal
-- akun kas/bank terkait. Rekonsiliasi yang selesai (bank_reconciliations) bersifat append-only dan mengunci baris yang sudah cocok.
-- Tidak mengubah jurnal yang ada; satu-satunya jurnal baru berasal dari post_statement_item (biaya bank, bunga, dll.).
-- Semua fungsi security invoker + search_path=public; penulisan tabel hanya lewat fungsi (bendera finora.bank_write).

create table if not exists bank_reconciliations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  cash_account_id uuid not null,
  statement_date date not null,
  statement_balance numeric(18,2) not null,
  ledger_balance numeric(18,2) not null,
  bank_only numeric(18,2) not null,      -- mutasi di bank yang belum ada di buku
  book_only numeric(18,2) not null,      -- transaksi di buku yang belum tampil di bank
  difference numeric(18,2) not null,     -- selisih yang belum terjelaskan (0 = rekonsiliasi bersih)
  notes text check (notes is null or length(notes) <= 500),
  completed_by uuid not null references auth.users(id),
  completed_at timestamptz not null default now(),
  unique (business_id, cash_account_id, statement_date),
  unique (business_id, id),
  foreign key (business_id, cash_account_id) references cash_accounts(business_id, id)
);

create table if not exists bank_statement_lines (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  cash_account_id uuid not null,
  line_date date not null,
  description text not null check (length(description) between 1 and 200),
  reference text check (reference is null or length(reference) <= 80),
  amount numeric(18,2) not null check (amount <> 0 and abs(amount) < 1e13),
  matched_line_id uuid references journal_lines(id),
  matched_at timestamptz,
  matched_by uuid references auth.users(id),
  reconciliation_id uuid,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (business_id, cash_account_id) references cash_accounts(business_id, id),
  foreign key (business_id, reconciliation_id) references bank_reconciliations(business_id, id),
  check (reconciliation_id is null or matched_line_id is not null)
);
create unique index if not exists bank_stmt_one_match on bank_statement_lines(matched_line_id) where matched_line_id is not null;
create index if not exists bank_stmt_acc_date on bank_statement_lines(business_id, cash_account_id, line_date);
create index if not exists bank_recon_acc on bank_reconciliations(business_id, cash_account_id, statement_date desc);

alter table bank_statement_lines enable row level security;
alter table bank_reconciliations enable row level security;
create policy bank_lines_sel on bank_statement_lines for select using (is_member(business_id));
create policy bank_lines_ins on bank_statement_lines for insert with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
create policy bank_lines_upd on bank_statement_lines for update using (is_member(business_id, array['owner','admin','accountant']::member_role[])) with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
create policy bank_lines_del on bank_statement_lines for delete using (is_member(business_id, array['owner','admin','accountant']::member_role[]));
create policy bank_recon_sel on bank_reconciliations for select using (is_member(business_id));
create policy bank_recon_ins on bank_reconciliations for insert with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));

-- Penjaga: tabel hanya berubah lewat fungsi di bawah.
create or replace function guard_bank_write() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('finora.bank_write', true), '') = '1' then return coalesce(new, old); end if;
  raise exception 'Data rekonsiliasi bank hanya dapat diubah lewat fungsi rekonsiliasi';
end $$;
drop trigger if exists bank_lines_guard on bank_statement_lines;
create trigger bank_lines_guard before insert or update or delete on bank_statement_lines for each row execute function guard_bank_write();
drop trigger if exists bank_recon_guard on bank_reconciliations;
create trigger bank_recon_guard before insert or update or delete on bank_reconciliations for each row execute function guard_bank_write();

-- Rekonsiliasi yang sudah selesai tidak dapat diubah atau dihapus (bahkan oleh fungsi).
create or replace function bank_recon_immutable() returns trigger language plpgsql set search_path = public as $$
begin raise exception 'Rekonsiliasi yang sudah selesai tidak dapat diubah atau dihapus'; end $$;
drop trigger if exists bank_recon_immutable_t on bank_reconciliations;
create trigger bank_recon_immutable_t before update or delete on bank_reconciliations for each row execute function bank_recon_immutable();

-- Utilitas internal: cek peran + nyalakan bendera tulis; kembalikan akun buku besar rekening.
create or replace function bank_begin(p_business uuid, p_cash uuid) returns uuid
language plpgsql security invoker set search_path = public as $$
declare gl uuid;
begin
  if not is_member(p_business, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat merekonsiliasi bank';
  end if;
  select account_id into gl from cash_accounts where id = p_cash and business_id = p_business and is_active;
  if gl is null then raise exception 'Rekening tidak ditemukan atau tidak aktif'; end if;
  perform set_config('finora.bank_write', '1', true);
  return gl;
end $$;

-- Baris jurnal akun rekening yang belum dicocokkan sampai tanggal tertentu (nilai bertanda: + masuk, - keluar).
create or replace function bank_ledger_open(p_business uuid, p_cash uuid, p_to date default null)
returns table(line_id uuid, entry_id uuid, number text, entry_date date, description text, amount numeric)
language sql stable security invoker set search_path = public as $$
  select l.id, e.id, e.number, e.entry_date, e.description, (l.debit - l.credit)
  from cash_accounts c
  join journal_lines l on l.business_id = c.business_id and l.account_id = c.account_id
  join journal_entries e on e.id = l.entry_id and e.status in ('posted','reversed')
  where c.id = p_cash and c.business_id = p_business and is_member(p_business)
    and (p_to is null or e.entry_date <= p_to)
    and not exists (select 1 from bank_statement_lines s where s.matched_line_id = l.id)
  order by e.entry_date, e.number
$$;

-- Angka rekonsiliasi untuk tanggal & saldo rekening koran. Selisih = saldo bank - (saldo buku + hanya di bank - hanya di buku).
create or replace function bank_recon_preview(p_business uuid, p_cash uuid, p_date date, p_statement_balance numeric)
returns table(ledger_balance numeric, bank_only numeric, book_only numeric, residual numeric)
language plpgsql stable security invoker set search_path = public as $$
declare gl uuid; lb numeric; bo numeric; kb numeric;
begin
  if not is_member(p_business) then raise exception 'Bukan anggota usaha ini'; end if;
  select account_id into gl from cash_accounts where id = p_cash and business_id = p_business;
  if gl is null then raise exception 'Rekening tidak ditemukan'; end if;
  select coalesce(sum(l.debit - l.credit), 0) into lb
    from journal_lines l join journal_entries e on e.id = l.entry_id and e.status in ('posted','reversed')
    where l.business_id = p_business and l.account_id = gl and e.entry_date <= p_date;
  select coalesce(sum(s.amount), 0) into bo from bank_statement_lines s
    where s.business_id = p_business and s.cash_account_id = p_cash and s.matched_line_id is null and s.line_date <= p_date;
  select coalesce(sum(o.amount), 0) into kb from bank_ledger_open(p_business, p_cash, p_date) o;
  return query select lb, bo, kb, p_statement_balance - (lb + bo - kb);
end $$;

-- Impor mutasi (maks. 500 baris per panggilan). p_lines = [{"date":"2026-11-30","description":"..","amount":-6500,"reference":".."}]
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
    if v_date < date '2000-01-01' or v_date > current_date + 1 then raise exception 'Tanggal mutasi di luar batas wajar: %', v_date; end if;
    insert into bank_statement_lines(business_id, cash_account_id, line_date, description, reference, amount, created_by)
      values (p_business, p_cash, v_date, v_desc, v_ref, round(v_amt, 2), auth.uid());
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function delete_statement_line(p_line uuid) returns void
language plpgsql security invoker set search_path = public as $$
declare s bank_statement_lines;
begin
  select * into s from bank_statement_lines where id = p_line for update;
  if not found then raise exception 'Mutasi tidak ditemukan'; end if;
  perform bank_begin(s.business_id, s.cash_account_id);
  if s.reconciliation_id is not null then raise exception 'Mutasi sudah masuk rekonsiliasi yang selesai'; end if;
  if s.matched_line_id is not null then raise exception 'Lepas pencocokan lebih dulu'; end if;
  delete from bank_statement_lines where id = p_line;
end $$;

-- Cocokkan satu mutasi dengan satu baris jurnal akun rekening (nilai harus sama persis).
create or replace function match_statement_line(p_line uuid, p_journal_line uuid) returns void
language plpgsql security invoker set search_path = public as $$
declare s bank_statement_lines; gl uuid; l journal_lines; st journal_status;
begin
  select * into s from bank_statement_lines where id = p_line for update;
  if not found then raise exception 'Mutasi tidak ditemukan'; end if;
  gl := bank_begin(s.business_id, s.cash_account_id);
  if s.reconciliation_id is not null then raise exception 'Mutasi sudah masuk rekonsiliasi yang selesai'; end if;
  if s.matched_line_id is not null then raise exception 'Mutasi sudah dicocokkan'; end if;
  select * into l from journal_lines where id = p_journal_line and business_id = s.business_id;
  if not found then raise exception 'Baris jurnal tidak ditemukan'; end if;
  if l.account_id <> gl then raise exception 'Baris jurnal bukan milik rekening ini'; end if;
  select status into st from journal_entries where id = l.entry_id;
  if st not in ('posted','reversed') then raise exception 'Jurnal belum diposting'; end if;
  if (l.debit - l.credit) <> s.amount then raise exception 'Jumlah tidak sama: mutasi % vs jurnal %', s.amount, (l.debit - l.credit); end if;
  if exists (select 1 from bank_statement_lines x where x.matched_line_id = l.id) then raise exception 'Baris jurnal sudah dicocokkan dengan mutasi lain'; end if;
  update bank_statement_lines set matched_line_id = l.id, matched_at = now(), matched_by = auth.uid() where id = s.id;
end $$;

create or replace function unmatch_statement_line(p_line uuid) returns void
language plpgsql security invoker set search_path = public as $$
declare s bank_statement_lines;
begin
  select * into s from bank_statement_lines where id = p_line for update;
  if not found then raise exception 'Mutasi tidak ditemukan'; end if;
  perform bank_begin(s.business_id, s.cash_account_id);
  if s.reconciliation_id is not null then raise exception 'Mutasi sudah masuk rekonsiliasi yang selesai'; end if;
  update bank_statement_lines set matched_line_id = null, matched_at = null, matched_by = null where id = s.id;
end $$;

-- Cocokkan otomatis: hanya bila pasangannya tunggal (jumlah sama, selisih tanggal <= p_days, tidak ada pesaing). Sisanya manual.
create or replace function auto_match_statement(p_business uuid, p_cash uuid, p_days integer default 3)
returns integer language plpgsql security invoker set search_path = public as $$
declare s record; cand uuid; n integer := 0; ncand integer; ncomp integer;
begin
  perform bank_begin(p_business, p_cash);
  if p_days < 0 or p_days > 31 then raise exception 'Rentang hari harus 0 sampai 31'; end if;
  for s in select id, line_date, amount from bank_statement_lines
           where business_id = p_business and cash_account_id = p_cash and matched_line_id is null and reconciliation_id is null
           order by line_date, created_at, id loop
    select count(*), min(o.line_id::text)::uuid into ncand, cand
      from bank_ledger_open(p_business, p_cash, null) o
      where o.amount = s.amount and abs(o.entry_date - s.line_date) <= p_days;
    continue when ncand <> 1;
    select count(*) into ncomp from bank_statement_lines x
      join bank_ledger_open(p_business, p_cash, null) o on o.line_id = cand
      where x.business_id = p_business and x.cash_account_id = p_cash and x.matched_line_id is null and x.reconciliation_id is null
        and x.amount = o.amount and abs(o.entry_date - x.line_date) <= p_days;
    continue when ncomp <> 1;
    update bank_statement_lines set matched_line_id = cand, matched_at = now(), matched_by = auth.uid() where id = s.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Mutasi yang belum ada di buku (biaya admin, bunga, dll.): buat jurnal ke akun lawan, lalu cocokkan otomatis.
create or replace function post_statement_item(p_line uuid, p_account uuid, p_description text default null)
returns uuid language plpgsql security invoker set search_path = public as $$
declare s bank_statement_lines; gl uuid; a accounts; eid uuid; jl uuid; desc_t text; amt numeric;
begin
  select * into s from bank_statement_lines where id = p_line for update;
  if not found then raise exception 'Mutasi tidak ditemukan'; end if;
  gl := bank_begin(s.business_id, s.cash_account_id);
  if s.reconciliation_id is not null then raise exception 'Mutasi sudah masuk rekonsiliasi yang selesai'; end if;
  if s.matched_line_id is not null then raise exception 'Mutasi sudah dicocokkan'; end if;
  select * into a from accounts where id = p_account and business_id = s.business_id and is_active;
  if not found then raise exception 'Akun lawan tidak valid'; end if;
  if a.is_cash or a.id = gl then raise exception 'Akun lawan tidak boleh akun kas/bank; gunakan transfer antar rekening'; end if;
  amt := abs(s.amount);
  desc_t := coalesce(nullif(btrim(p_description), ''), s.description);
  if s.amount > 0 then
    eid := create_journal_entry(s.business_id, 'BNK-' || to_char(s.line_date,'YYYYMMDD') || '-' || upper(substr(gen_random_uuid()::text,1,6)), s.line_date,
      left('Rekening koran: ' || desc_t, 200), 'cash_in',
      jsonb_build_array(jsonb_build_object('account_id', gl, 'debit', amt, 'credit', 0), jsonb_build_object('account_id', a.id, 'debit', 0, 'credit', amt)));
  else
    eid := create_journal_entry(s.business_id, 'BNK-' || to_char(s.line_date,'YYYYMMDD') || '-' || upper(substr(gen_random_uuid()::text,1,6)), s.line_date,
      left('Rekening koran: ' || desc_t, 200), 'cash_out',
      jsonb_build_array(jsonb_build_object('account_id', a.id, 'debit', amt, 'credit', 0), jsonb_build_object('account_id', gl, 'debit', 0, 'credit', amt)));
  end if;
  select id into jl from journal_lines where entry_id = eid and account_id = gl;
  update bank_statement_lines set matched_line_id = jl, matched_at = now(), matched_by = auth.uid() where id = s.id;
  return eid;
end $$;

-- Selesaikan rekonsiliasi per tanggal. Selisih tak terjelaskan harus 0, atau wajib diberi catatan. Tanggal harus lebih baru dari rekonsiliasi terakhir.
create or replace function complete_reconciliation(p_business uuid, p_cash uuid, p_date date, p_statement_balance numeric, p_notes text default null)
returns uuid language plpgsql security invoker set search_path = public as $$
declare pv record; rid uuid; last_d date; note_t text := nullif(btrim(coalesce(p_notes,'')), '');
begin
  perform bank_begin(p_business, p_cash);
  if p_date is null or p_date > current_date then raise exception 'Tanggal rekonsiliasi tidak boleh di masa depan'; end if;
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

revoke all on function bank_begin(uuid, uuid), bank_ledger_open(uuid, uuid, date), bank_recon_preview(uuid, uuid, date, numeric), import_statement_lines(uuid, uuid, jsonb),
  delete_statement_line(uuid), match_statement_line(uuid, uuid), unmatch_statement_line(uuid), auto_match_statement(uuid, uuid, integer),
  post_statement_item(uuid, uuid, text), complete_reconciliation(uuid, uuid, date, numeric, text), guard_bank_write(), bank_recon_immutable() from public, anon;
grant execute on function bank_ledger_open(uuid, uuid, date), bank_recon_preview(uuid, uuid, date, numeric), import_statement_lines(uuid, uuid, jsonb),
  delete_statement_line(uuid), match_statement_line(uuid, uuid), unmatch_statement_line(uuid), auto_match_statement(uuid, uuid, integer),
  post_statement_item(uuid, uuid, text), complete_reconciliation(uuid, uuid, date, numeric, text) to authenticated;
-- bank_begin dipanggil dari dalam fungsi security invoker oleh pengguna terautentikasi, jadi perlu EXECUTE.
grant execute on function bank_begin(uuid, uuid) to authenticated;
