-- 0022: koreksi data satu kali (13 Des 2026, bisnis e08735a6): sisa jurnal aktif INV-202612-025A8C setelah faktur dibatalkan.
-- Faktur sudah dibatalkan (alasan "Salah tanggal") tetapi dua jurnal pembalik terakhir masih posted dan aktif:
-- REV-REV-JU-INV-202612-025A8C (penjualan) dan REV-REV-REV-REV-PAY-20261213-a6bb8b (pembayaran). Keduanya dibalik dengan tanggal 2026-12-13.
-- Memakai reverse_journal_entry biasa (bukan ubah langsung), jadi jejak audit tetap utuh.
do $$
declare uid uuid; b uuid := 'e08735a6-e4da-460c-bb31-31b394f47490'; e record; n int := 0;
begin
  select user_id into uid from business_members where business_id = b and role = 'owner' limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  for e in select id from journal_entries where business_id = b and status = 'posted'
           and number in ('REV-REV-JU-INV-202612-025A8C', 'REV-REV-REV-REV-PAY-20261213-a6bb8b') loop
    perform reverse_journal_entry(e.id, date '2026-12-13'); n := n + 1;
  end loop;
  if n <> 2 then raise exception 'Diharapkan 2 jurnal, terbalik %', n; end if;
end $$;
