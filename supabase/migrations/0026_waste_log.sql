-- 0026: pencatatan waste (barang terbuang/rusak/kedaluwarsa/sisa) untuk produk bersetok.
-- Tidak mengubah data lama. Objek baru: tabel waste_logs, fungsi record_waste. Bergantung pada 0023 (bendera stok) dan 0025 (hak minimal).
-- Efek akuntansi satu transaksi: stok & nilai persediaan produk berkurang (rata-rata tertimbang, sama dengan penjualan),
--   pergerakan stok 'adjustment' bernilai negatif, jurnal: Dr 6-1700 Beban Waste / Cr 1-1400 Persediaan.
--   Akun 6-1700 dibuat otomatis per usaha saat waste pertama dicatat (usaha lama tidak perlu migrasi data).
-- Hak: record_waste (posting langsung) hanya owner/admin/accountant (selaras adjust_stock). Staf mengajukan lewat request_waste;
--   owner/admin/accountant memproses lewat review_waste (setuju => record_waste dalam transaksi yang sama). Tabel waste_requests meniru alur opname (0025).
-- Log waste tidak dapat diubah atau dihapus; koreksi lewat penyesuaian stok.
create table waste_logs (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  product_id uuid not null references products(id),
  qty numeric(18,4) not null check (qty > 0),
  total_cost numeric(18,2) not null check (total_cost >= 0),
  reason text not null check (reason in ('kedaluwarsa','rusak','gosong','tumpah','sisa_tidak_terjual','lainnya')),
  note text check (note is null or length(note) <= 300),
  waste_date date not null,
  movement_id uuid references inventory_movements(id),
  journal_entry_id uuid references journal_entries(id),
  created_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);
create index waste_logs_biz_idx on waste_logs(business_id, waste_date desc);
alter table waste_logs enable row level security;
create policy waste_sel on waste_logs for select using (is_member(business_id));
create policy waste_ins on waste_logs for insert with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
revoke all on waste_logs from anon;
revoke update, delete, truncate, references, trigger on waste_logs from authenticated;
create trigger trg_waste_logs_audit after insert on waste_logs for each row execute function write_audit();

create or replace function guard_waste_write() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op <> 'INSERT' then raise exception 'Catatan waste tidak dapat diubah atau dihapus; koreksi dengan penyesuaian stok'; end if;
  if coalesce(current_setting('finora.waste_write', true), '') <> '1' then
    raise exception 'Waste hanya dapat dicatat lewat record_waste'; end if;
  return new;
end $$;
revoke all on function guard_waste_write() from public, anon;
create trigger trg_waste_logs_guard before insert or update or delete on waste_logs for each row execute function guard_waste_write();

create or replace function record_waste(p_business uuid, p_product uuid, p_qty numeric, p_date date, p_reason text, p_note text default null)
returns uuid language plpgsql set search_path = public as $$
declare pr products; val numeric; inv uuid; wst uuid; jid uuid; mov uuid; wid uuid; today date := jakarta_today();
begin
  if not is_member(p_business, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat mencatat waste'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'Jumlah waste harus lebih dari nol'; end if;
  if p_date is null or p_date > today then raise exception 'Tanggal waste tidak valid'; end if;
  if p_reason is null or p_reason not in ('kedaluwarsa','rusak','gosong','tumpah','sisa_tidak_terjual','lainnya') then
    raise exception 'Alasan waste tidak valid'; end if;
  select * into pr from products where id = p_product and business_id = p_business and deleted_at is null for update;
  if not found then raise exception 'Produk tidak ditemukan'; end if;
  if p_qty > pr.stock_qty then raise exception 'Jumlah waste melebihi stok % (tersisa %)', pr.name, pr.stock_qty; end if;
  val := case when p_qty = pr.stock_qty then pr.stock_value else round(p_qty * pr.stock_value / pr.stock_qty, 2) end;

  select id into inv from accounts where business_id = p_business and code = '1-1400';
  if inv is null then raise exception 'Bagan akun standar tidak lengkap'; end if;
  select id into wst from accounts where business_id = p_business and code = '6-1700';
  if wst is null then
    insert into accounts(business_id, code, name, type, normal_balance, is_default)
      values (p_business, '6-1700', 'Beban Waste (Barang Terbuang)', 'expense', 'debit', false) returning id into wst;
  end if;

  if val > 0 then
    jid := create_journal_entry(p_business, 'WST-' || to_char(p_date, 'YYYYMMDD') || '-' || upper(substr(gen_random_uuid()::text, 1, 6)), p_date,
      'Waste ' || pr.name || ' (' || p_reason || ')', 'general',
      jsonb_build_array(jsonb_build_object('account_id', wst, 'debit', val, 'credit', 0),
                        jsonb_build_object('account_id', inv, 'debit', 0, 'credit', val)), true);
  end if;

  perform set_config('finora.stock_write', '1', true);
  update products set stock_qty = stock_qty - p_qty, stock_value = stock_value - val, updated_at = now() where id = pr.id;
  insert into inventory_movements(business_id, product_id, movement, qty, unit_cost, total_cost, moved_on, journal_entry_id, created_by)
    values (p_business, pr.id, 'adjustment', -p_qty, round(val / p_qty, 4), val, p_date, jid, auth.uid()) returning id into mov;
  perform set_config('finora.stock_write', '', true);

  perform set_config('finora.waste_write', '1', true);
  insert into waste_logs(business_id, product_id, qty, total_cost, reason, note, waste_date, movement_id, journal_entry_id)
    values (p_business, pr.id, p_qty, val, p_reason, nullif(trim(coalesce(p_note, '')), ''), p_date, mov, jid) returning id into wid;
  perform set_config('finora.waste_write', '', true);
  return wid;
end $$;
revoke all on function record_waste(uuid, uuid, numeric, date, text, text) from public, anon;
grant execute on function record_waste(uuid, uuid, numeric, date, text, text) to authenticated;

-- Permintaan waste dari staf (menunggu persetujuan; belum mengubah stok maupun jurnal).
create table waste_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  product_id uuid not null references products(id),
  qty numeric(18,4) not null check (qty > 0),
  reason text not null check (reason in ('kedaluwarsa','rusak','gosong','tumpah','sisa_tidak_terjual','lainnya')),
  note text check (note is null or length(note) <= 300),
  waste_date date not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_by uuid not null default auth.uid() references auth.users(id),
  reviewed_by uuid, reviewed_at timestamptz, review_note text, waste_log_id uuid,
  created_at timestamptz not null default now()
);
create index waste_requests_biz_idx on waste_requests(business_id, status, created_at desc);
alter table waste_requests enable row level security;
create policy wr_sel on waste_requests for select using (is_member(business_id));
create policy wr_ins on waste_requests for insert
  with check (is_member(business_id, array['owner','admin','accountant','staff']::member_role[]) and status = 'pending' and reviewed_by is null);
create policy wr_upd on waste_requests for update
  using (is_member(business_id, array['owner','admin','accountant']::member_role[]))
  with check (is_member(business_id, array['owner','admin','accountant']::member_role[]));
revoke all on waste_requests from anon;
revoke delete, truncate, references, trigger on waste_requests from authenticated;
create trigger trg_waste_requests_audit after insert or update on waste_requests for each row execute function write_audit();

create or replace function guard_waste_request() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    if coalesce(current_setting('finora.waste_review', true), '') <> '1' then
      raise exception 'Permintaan waste hanya dapat diproses lewat review_waste'; end if;
    if old.status <> 'pending' then raise exception 'Permintaan sudah diproses dan tidak dapat diubah'; end if;
    if (new.business_id, new.product_id, new.qty, new.reason, new.note, new.waste_date, new.requested_by, new.created_at)
       is distinct from (old.business_id, old.product_id, old.qty, old.reason, old.note, old.waste_date, old.requested_by, old.created_at) then
      raise exception 'Isi permintaan tidak dapat diubah'; end if;
    if new.status not in ('approved','rejected') then raise exception 'Status tidak valid'; end if;
  end if;
  return new;
end $$;
revoke all on function guard_waste_request() from public, anon;
create trigger trg_waste_request_guard before update on waste_requests for each row execute function guard_waste_request();

create or replace function request_waste(p_business uuid, p_product uuid, p_qty numeric, p_date date, p_reason text, p_note text default null)
returns uuid language plpgsql set search_path = public as $$
declare rid uuid; pr products;
begin
  if not is_member(p_business, array['owner','admin','accountant','staff']::member_role[]) then
    raise exception 'Anda tidak berhak mengajukan waste'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'Jumlah waste harus lebih dari nol'; end if;
  if p_date is null or p_date > jakarta_today() then raise exception 'Tanggal waste tidak valid'; end if;
  if p_reason is null or p_reason not in ('kedaluwarsa','rusak','gosong','tumpah','sisa_tidak_terjual','lainnya') then
    raise exception 'Alasan waste tidak valid'; end if;
  select * into pr from products where id = p_product and business_id = p_business and deleted_at is null;
  if not found then raise exception 'Produk tidak ditemukan'; end if;
  if p_qty > pr.stock_qty then raise exception 'Jumlah waste melebihi stok % (tersisa %)', pr.name, pr.stock_qty; end if;
  insert into waste_requests(business_id, product_id, qty, reason, note, waste_date)
    values (p_business, p_product, p_qty, p_reason, nullif(trim(coalesce(p_note, '')), ''), p_date) returning id into rid;
  return rid;
end $$;

create or replace function review_waste(p_request uuid, p_approve boolean, p_note text default null)
returns void language plpgsql set search_path = public as $$
declare r waste_requests; wid uuid;
begin
  select * into r from waste_requests where id = p_request for update;
  if not found then raise exception 'Permintaan tidak ditemukan'; end if;
  if not is_member(r.business_id, array['owner','admin','accountant']::member_role[]) then
    raise exception 'Hanya pemilik, admin, atau akuntan yang dapat memproses permintaan waste'; end if;
  if r.status <> 'pending' then raise exception 'Permintaan sudah diproses'; end if;
  if p_approve then
    wid := record_waste(r.business_id, r.product_id, r.qty, r.waste_date, r.reason,
      trim(both ' ' from left(coalesce(r.note, ''), 270) || ' (diajukan staf)'));
  end if;
  perform set_config('finora.waste_review', '1', true);
  update waste_requests set status = case when p_approve then 'approved' else 'rejected' end, reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = nullif(trim(coalesce(p_note, '')), ''), waste_log_id = wid where id = p_request;
  perform set_config('finora.waste_review', '', true);
end $$;
revoke all on function request_waste(uuid, uuid, numeric, date, text, text), review_waste(uuid, boolean, text) from public, anon;
grant execute on function request_waste(uuid, uuid, numeric, date, text, text), review_waste(uuid, boolean, text) to authenticated;
