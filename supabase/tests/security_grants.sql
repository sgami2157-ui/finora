-- Tes hanya-baca (aman di produksi): kebersihan hak akses fungsi di skema public. Hasil sukses = exception 'ROLLBACK_OK ...'.
begin;
do $$
declare n int; l text;
begin
  -- 1. anon tidak boleh mengeksekusi fungsi apa pun di public
  select count(*), string_agg(p.proname, ',') into n, l from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.prokind = 'f' and has_function_privilege('anon', p.oid, 'execute')
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  if n <> 0 then raise exception 'GAGAL: anon dapat mengeksekusi % fungsi: %', n, l; end if;

  -- 2. SECURITY DEFINER hanya untuk daftar yang disengaja (onboarding, evaluasi RLS, trigger profil/audit)
  select count(*), string_agg(p.proname, ',') into n, l from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.prokind = 'f' and p.prosecdef and p.proname not in ('create_business','is_member','handle_new_user','write_audit')
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  if n <> 0 then raise exception 'GAGAL: SECURITY DEFINER tak terdaftar: %', l; end if;

  -- 3. Semua fungsi aplikasi memiliki search_path tetap
  select count(*), string_agg(p.proname, ',') into n, l from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.prokind = 'f' and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%');
  if n <> 0 then raise exception 'GAGAL: fungsi tanpa search_path tetap: %', l; end if;

  -- 4. Fungsi SECURITY DEFINER tidak dapat dieksekusi anon, dan RLS aktif di semua tabel public
  select count(*), string_agg(c.relname, ',') into n, l from pg_class c join pg_namespace ns on ns.oid = c.relnamespace where ns.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;
  if n <> 0 then raise exception 'GAGAL: tabel tanpa RLS: %', l; end if;

  -- 5. Tabel keuangan: anon tidak punya hak tabel apa pun
  select count(*), string_agg(c.relname, ',') into n, l from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind = 'r' and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('anon', c.oid, 'insert') or has_table_privilege('anon', c.oid, 'update') or has_table_privilege('anon', c.oid, 'delete'));
  if n <> 0 then raise exception 'GAGAL: anon punya hak tabel pada: %', l; end if;

  -- 6. TRUNCATE/TRIGGER/REFERENCES tidak dimiliki anon maupun authenticated (TRUNCATE melewati RLS dan trigger penjaga)
  select count(*), string_agg(c.relname, ',') into n, l from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind = 'r' and exists (select 1 from unnest(array['anon','authenticated']) r, unnest(array['truncate','trigger','references']) pv where has_table_privilege(r, c.oid, pv));
  if n <> 0 then raise exception 'GAGAL: TRUNCATE/TRIGGER/REFERENCES masih dimiliki klien pada: %', l; end if;

  raise exception 'ROLLBACK_OK anon tanpa EXECUTE di public, SECURITY DEFINER hanya daftar sengaja, search_path tetap di semua fungsi, RLS aktif di semua tabel, anon tanpa hak tabel';
end $$;
rollback;
