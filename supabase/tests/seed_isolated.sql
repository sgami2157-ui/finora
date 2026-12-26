-- Seed untuk database uji TERISOLASI saja (dipanggil scripts/db-test.sh). Jangan dijalankan di produksi.
-- Menyediakan satu pemilik dan satu bisnis agar tes yang memakai "limit 1" punya data.
insert into auth.users(id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','owner@test.local');
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
create temp table seed_ctx(biz uuid);
insert into seed_ctx select create_business('Usaha Uji');
select create_cash_account(biz, 'Kas Uji', 'cash', null, null, 0, jakarta_today()) from seed_ctx;
commit;
