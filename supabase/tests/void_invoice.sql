-- Tes rollback-only (0019): tanggal pembalik, blokir jurnal terhubung, Batalkan faktur (penjualan + pembelian + stok), kasus pembalikan sebagian.
-- Hasil sukses = exception 'ROLLBACK_OK ...'. Catatan: bendera finora.* bertahan sepanjang transaksi, jadi tes mematikannya sebelum menguji penjaga.
begin;
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  b uuid := (select id from businesses limit 1); c uuid; ca uuid; exp_acc uuid; d date := jakarta_today();
  e1 uuid; e2 uuid; r1 uuid; r2 uuid; pid uuid; pur uuid; s1 uuid; s2 uuid; s3 uuid; j uuid; res jsonb; q numeric; v numeric; n int;
  base numeric; after_ numeric; ok boolean; st text;
begin
  select id, account_id into c, ca from cash_accounts where business_id = b and is_active limit 1;
  select id into exp_acc from accounts where business_id = b and type = 'expense' and not is_cash and is_active limit 1;
  select coalesce(sum(l.debit - l.credit), 0) into base from journal_lines l join journal_entries e on e.id = l.entry_id and e.status in ('posted','reversed')
    join accounts a on a.id = l.account_id where l.business_id = b and (a.code in ('1-1300','1-1400','4-1100','5-1100') or a.id = ca);

  -- 1. Tanggal pembalik tidak pernah lebih awal dari jurnal asli, dan default = hari ini WIB
  e1 := create_journal_entry(b, 'TST-A-' || substr(gen_random_uuid()::text,1,6), d + 3, 'uji tanggal masa depan', 'general',
    jsonb_build_array(jsonb_build_object('account_id', exp_acc, 'debit', 1000, 'credit', 0), jsonb_build_object('account_id', ca, 'debit', 0, 'credit', 1000)));
  r1 := reverse_journal_entry(e1, d - 5);
  if (select entry_date from journal_entries where id = r1) <> d + 3 then raise exception 'GAGAL: pembalik lebih awal dari asli'; end if;
  e2 := create_journal_entry(b, 'TST-B-' || substr(gen_random_uuid()::text,1,6), d - 2, 'uji tanggal lampau', 'general',
    jsonb_build_array(jsonb_build_object('account_id', exp_acc, 'debit', 500, 'credit', 0), jsonb_build_object('account_id', ca, 'debit', 0, 'credit', 500)));
  r2 := reverse_journal_entry(e2);
  if (select entry_date from journal_entries where id = r2) <> d then raise exception 'GAGAL: tanggal default pembalik % (harus % = hari ini WIB)', (select entry_date from journal_entries where id = r2), d; end if;

  -- 2. Faktur, pembayaran, stok
  pid := create_product(b, 'UJI-STOK-' || substr(gen_random_uuid()::text,1,6), null, 2500);
  pur := stock_in(b, pid, 10, 1000, d, 'Pemasok uji', null, c);
  s1 := create_sale(b, d, null, 'Pelanggan uji', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 4, 'unit_price', 2500)), 0, null, c);
  select stock_qty, stock_value into q, v from products where id = pid;
  if q <> 6 or v <> 6000 then raise exception 'GAGAL: stok setelah jual % / % (harus 6 / 6000)', q, v; end if;

  -- 3. Jurnal terhubung tidak boleh dibalik sendirian (faktur, pembayaran, HPP)
  for j in select journal_entry_id from invoices where id in (pur, s1) union select journal_entry_id from payments where invoice_id in (pur, s1)
           union select journal_entry_id from inventory_movements where invoice_id in (pur, s1) loop
    begin perform reverse_journal_entry(j); raise exception 'GAGAL: jurnal terhubung % bisa dibalik sendirian', j;
    exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  end loop;

  -- 4. Pembelian tidak bisa dibatalkan selagi stoknya sudah terpakai
  begin perform void_invoice(pur, 'uji', null); raise exception 'GAGAL: pembelian dengan stok terpakai dibatalkan';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; if sqlerrm not like 'Stok %sudah terpakai%' then raise exception 'GAGAL: pesan salah: %', sqlerrm; end if; end;
  begin perform void_invoice(s1, '  ', null); raise exception 'GAGAL: alasan kosong diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;

  -- 5. Batalkan penjualan: semua jurnal aktif dibalik, stok kembali, faktur ditandai
  res := void_invoice(s1, 'uji batal penjualan', null);
  perform set_config('finora.void_write', '', true);
  if (res->>'reversed')::int <> 3 then raise exception 'GAGAL: jurnal dibalik % (harus 3: faktur, bayar, HPP)', res; end if;
  select stock_qty, stock_value into q, v from products where id = pid;
  if q <> 10 or v <> 10000 then raise exception 'GAGAL: stok setelah batal % / % (harus 10 / 10000)', q, v; end if;
  if (select deleted_at from invoices where id = s1) is null or (select void_reason from invoices where id = s1) <> 'uji batal penjualan' then raise exception 'GAGAL: faktur belum ditandai batal'; end if;
  select count(*) into n from journal_entries e where e.id in (select journal_entry_id from invoices where id = s1 union select journal_entry_id from payments where invoice_id = s1 union select journal_entry_id from inventory_movements where invoice_id = s1 and movement = 'out') and e.status <> 'reversed';
  if n <> 0 then raise exception 'GAGAL: % jurnal asli belum berstatus reversed', n; end if;
  begin perform void_invoice(s1, 'ulang', null); raise exception 'GAGAL: pembatalan ganda diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;

  -- 6. Penjaga: kolom pembatalan tidak bisa diubah langsung dari klien
  perform set_config('finora.fin_write', '', true); perform set_config('finora.stock_write', '', true);
  begin update invoices set void_reason = 'curang' where id = s1; raise exception 'GAGAL: void_reason bisa diubah langsung';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;

  -- 7. Kasus produksi DB9923: jurnal penjualan sudah dibalik manual, pembayaran dan HPP masih aktif
  s2 := create_sale(b, d, null, 'Pelanggan uji 2', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 2, 'unit_price', 3000)), 0, null, c);
  perform set_config('finora.void_write', '1', true);
  perform reverse_journal_entry((select journal_entry_id from invoices where id = s2), d);
  perform set_config('finora.void_write', '', true);
  res := void_invoice(s2, 'uji pembalikan sebagian', null);
  perform set_config('finora.void_write', '', true);
  if (res->>'reversed')::int <> 2 or (res->>'skipped')::int <> 1 then raise exception 'GAGAL: kasus sebagian: % (harus 2 dibalik, 1 dilewati)', res; end if;
  select stock_qty into q from products where id = pid;
  if q <> 10 then raise exception 'GAGAL: stok kasus sebagian % (harus 10)', q; end if;

  -- 7b. Kasus 025A8C: jurnal penjualan dibalik lalu dibalik lagi (ujung rantai kedalaman 2 = aktif). Batalkan faktur harus membalik ujung rantai itu.
  s3 := create_sale(b, d, null, 'Pelanggan uji 3', jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1, 'unit_price', 3000)), 0, null, c);
  perform set_config('finora.void_write', '1', true);
  r1 := reverse_journal_entry((select journal_entry_id from invoices where id = s3), d);
  perform reverse_journal_entry(r1, d);
  perform set_config('finora.void_write', '', true);
  res := void_invoice(s3, 'uji rantai pembalikan', null);
  perform set_config('finora.void_write', '', true);
  if (res->>'reversed')::int <> 3 then raise exception 'GAGAL: rantai: % (harus 3 dibalik: ujung rantai, bayar, HPP)', res; end if;
  select stock_qty into q from products where id = pid;
  if q <> 10 then raise exception 'GAGAL: stok kasus rantai % (harus 10)', q; end if;
  select count(*) into n from journal_entries e where e.business_id = b and e.status = 'posted' and e.kind = 'reversal'
    and e.reverses_id in (select id from journal_entries where reverses_id = (select journal_entry_id from invoices where id = s3)) ;
  if n <> 0 then raise exception 'GAGAL: ujung rantai masih aktif (%)', n; end if;

  -- 8. Sekarang pembelian boleh dibatalkan (stok utuh) dan stok jadi nol
  res := void_invoice(pur, 'uji batal pembelian', null);
  select stock_qty, stock_value into q, v from products where id = pid;
  if q <> 0 or v <> 0 then raise exception 'GAGAL: stok setelah batal beli % / %', q, v; end if;

  -- 9. Saldo akun terkait kembali ke semula; semua jurnal seimbang
  select coalesce(sum(l.debit - l.credit), 0) into after_ from journal_lines l join journal_entries e on e.id = l.entry_id and e.status in ('posted','reversed')
    join accounts a on a.id = l.account_id where l.business_id = b and (a.code in ('1-1300','1-1400','4-1100','5-1100') or a.id = ca);
  if after_ - base <> 0 then raise exception 'GAGAL: saldo akun berubah % setelah semua dibatalkan', after_ - base; end if;
  select (select coalesce(sum(debit),0) from journal_lines where business_id = b) = (select coalesce(sum(credit),0) from journal_lines where business_id = b) into ok;
  if not ok then raise exception 'GAGAL: jurnal tidak seimbang'; end if;
  select count(*) into n from (select entry_id from journal_lines group by entry_id having sum(debit) <> sum(credit)) x;
  if n <> 0 then raise exception 'GAGAL: % jurnal timpang', n; end if;
  raise exception 'ROLLBACK_OK tanggal pembalik >= asli & default WIB, jurnal terhubung diblokir, batal penjualan (3 jurnal + stok), pembelian ditolak saat stok terpakai lalu berhasil, kasus sebagian, kasus rantai pembalikan, penjaga kolom, saldo kembali, jurnal seimbang';
end $$;
rollback;
