-- Ringkasan tanda tangan skema per bagian (jumlah baris + hash). Gunakan untuk membandingkan dua database dengan cepat.
-- Dihasilkan dari schema_signature.sql; bila bagian berbeda, jalankan schema_signature.sql di kedua sisi dan diff.
select left(line, 1) as kind, count(*) as n, md5(string_agg(line, E'\n' order by line)) as hash from (
-- Tanda tangan skema (schema signature): keluaran deterministik dari struktur skema `public`.
-- Dipakai untuk membandingkan database hasil migrasi dari kosong dengan produksi (hanya-baca; aman dijalankan di produksi).
-- Tidak memuat data. Hash fungsi dihitung dari badan fungsi tanpa komentar dan dengan spasi dinormalkan, sehingga perbedaan komentar/format saja tidak dianggap drift. Dijalankan: psql -At -f supabase/baseline/schema_signature.sql
select '## tables' as line union all
select 'T ' || c.relname || ' rls=' || c.relrowsecurity || ' force=' || c.relforcerowsecurity
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r'
union all select '## columns'
union all select 'C ' || table_name || '.' || column_name || ' ' || data_type || ' null=' || is_nullable || ' def=' || coalesce(column_default, '-')
  from information_schema.columns where table_schema = 'public'
union all select '## constraints'
union all select 'K ' || c.relname || ' ' || co.conname || ' ' || pg_get_constraintdef(co.oid)
  from pg_constraint co join pg_class c on c.oid = co.conrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public'
union all select '## indexes'
union all select 'I ' || indexname || ' ' || indexdef from pg_indexes where schemaname = 'public'
union all select '## policies'
union all select 'P ' || tablename || ' ' || policyname || ' ' || cmd || ' q=' || coalesce(qual, '-') || ' wc=' || coalesce(with_check, '-')
  from pg_policies where schemaname = 'public'
union all select '## triggers'
union all select 'G ' || c.relname || ' ' || t.tgname || ' en=' || t.tgenabled::text || ' ' || pg_get_triggerdef(t.oid)
  from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal
union all select '## functions'
union all select 'F ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ') sec=' || case when p.prosecdef then 'definer' else 'invoker' end
  || ' cfg=' || coalesce(array_to_string(p.proconfig, ','), '-')
  || ' anon=' || has_function_privilege('anon', p.oid, 'execute') || ' auth=' || has_function_privilege('authenticated', p.oid, 'execute')
  || ' md5=' || md5(regexp_replace(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), '\s+', ' ', 'g'))
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f' and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all select 'A ' || c.relname || ' anon=' || concat_ws('', case when has_table_privilege('anon', c.oid, 'select') then 's' end, case when has_table_privilege('anon', c.oid, 'insert') then 'i' end, case when has_table_privilege('anon', c.oid, 'update') then 'u' end, case when has_table_privilege('anon', c.oid, 'delete') then 'd' end)
  || ' auth=' || concat_ws('', case when has_table_privilege('authenticated', c.oid, 'select') then 's' end, case when has_table_privilege('authenticated', c.oid, 'insert') then 'i' end, case when has_table_privilege('authenticated', c.oid, 'update') then 'u' end, case when has_table_privilege('authenticated', c.oid, 'delete') then 'd' end)
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r'
union all select '## enums'
union all select 'E ' || t.typname || ' ' || string_agg(e.enumlabel, ',' order by e.enumsortorder)
  from pg_type t join pg_enum e on e.enumtypid = t.oid join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' group by t.typname
) s where line not like '##%' group by 1 order by 1;
