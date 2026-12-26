-- Fixture aktivitas untuk tes UPGRADE (database uji terisolasi): membuat data nyata lewat RPC resmi sebelum migrasi baru diterapkan.
-- Dipanggil scripts/db-test.sh upgrade. Commit permanen di database uji saja.
begin;
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare b uuid := (select business_id from business_members where role = 'owner' limit 1); c uuid; p1 uuid; p2 uuid; d date := jakarta_today(); i uuid;
begin
  select id into c from cash_accounts where business_id = b and is_active limit 1;
  p1 := create_product(b, 'FIX-A', null, 8000); p2 := create_product(b, 'FIX-B', null, 12000);
  perform stock_in(b, p1, 20, 3000, d, 'Pemasok fixture', null, c);
  perform stock_in(b, p2, 10, 5000, d, 'Pemasok fixture', null, c);
  i := create_sale(b, d, null, 'Pelanggan fixture', jsonb_build_array(jsonb_build_object('product_id', p1, 'qty', 4, 'unit_price', 8000), jsonb_build_object('product_id', p2, 'qty', 2, 'unit_price', 12000)), 0, null, c);
  perform create_sale(b, d, null, 'Pelanggan fixture 2', jsonb_build_array(jsonb_build_object('product_id', p1, 'qty', 1, 'unit_price', 8000)), 0, null, c);
  perform adjust_stock(b, p2, 7, null, d, 'fixture opname');
  perform void_invoice(i, 'fixture batal', null);
end $$;
commit;
