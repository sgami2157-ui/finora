-- Tes rollback-only: rekonsiliasi bank. Hasil sukses = exception 'ROLLBACK_OK ...'.
begin;
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from business_members where role = 'owner' limit 1), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare b uuid := (select id from businesses limit 1); c uuid; ca uuid; d date := jakarta_today(); exp_acc uuid;
        pv record; pv0 record; n int; l_in uuid; l_out uuid; l_fee uuid; l_int uuid; rid uuid; ok boolean; lb_before numeric; lb_after numeric;
begin
  select id, account_id into c, ca from cash_accounts where business_id = b and is_active limit 1;
  if c is null then raise exception 'GAGAL: tidak ada rekening untuk diuji'; end if;
  select id into exp_acc from accounts where business_id = b and type = 'expense' and not is_cash and is_active limit 1;
  if exp_acc is null then raise exception 'GAGAL: tidak ada akun beban'; end if;
  select * into pv0 from bank_recon_preview(b, c, d, 0);
  -- Transaksi buku: setoran 512345.67, penarikan 187654.33, setoran 777.77 (hanya di buku)
  perform record_owner_equity(b, c, 'capital', 512345.67, d, 'uji bank');
  perform record_owner_equity(b, c, 'drawing', 187654.33, d, 'uji bank');
  perform record_owner_equity(b, c, 'capital', 777.77, d, 'uji bank');
  -- Mutasi bank: +512345.67, -187654.33 (cocok), -6500 (biaya admin), +1234 (bunga, tidak diposting)
  n := import_statement_lines(b, c, jsonb_build_array(
    jsonb_build_object('date', d, 'description', 'TRSF MASUK', 'amount', 512345.67, 'reference', 'R1'),
    jsonb_build_object('date', d, 'description', 'TRSF KELUAR', 'amount', -187654.33),
    jsonb_build_object('date', d, 'description', 'BIAYA ADMIN', 'amount', -6500),
    jsonb_build_object('date', d, 'description', 'BUNGA', 'amount', 1234)));
  if n <> 4 then raise exception 'GAGAL: impor % baris (harus 4)', n; end if;
  -- Auto-match hanya pasangan tunggal: 2 baris
  n := auto_match_statement(b, c, 3);
  if n <> 2 then raise exception 'GAGAL: auto-match % (harus 2)', n; end if;
  -- Jurnal biaya admin dibuat dari mutasi, otomatis cocok
  select id into l_fee from bank_statement_lines where business_id = b and description = 'BIAYA ADMIN';
  perform post_statement_item(l_fee, exp_acc, null);
  if (select matched_line_id from bank_statement_lines where id = l_fee) is null then raise exception 'GAGAL: biaya admin tidak cocok setelah diposting'; end if;
  select * into pv from bank_recon_preview(b, c, d, 0);
  -- bank_only = bunga 1234; book_only = pembukuan awal + 777.77
  if pv.bank_only <> 1234 then raise exception 'GAGAL: bank_only % (harus 1234)', pv.bank_only; end if;
  if pv.book_only - pv0.book_only <> 777.77 then raise exception 'GAGAL: book_only bertambah % (harus 777.77)', pv.book_only - pv0.book_only; end if;
  if pv.ledger_balance - pv0.ledger_balance <> (512345.67 - 187654.33 + 777.77 - 6500) then raise exception 'GAGAL: saldo buku salah %', pv.ledger_balance - pv0.ledger_balance; end if;
  -- Saldo bank yang benar = buku + bank_only - book_only => selisih 0
  select * into pv from bank_recon_preview(b, c, d, pv.ledger_balance + pv.bank_only - pv.book_only);
  if pv.residual <> 0 then raise exception 'GAGAL: residual % (harus 0)', pv.residual; end if;
  -- Saldo bank salah tanpa catatan ditolak
  begin perform complete_reconciliation(b, c, d, pv.ledger_balance + 50, null); raise exception 'GAGAL: selisih tanpa catatan diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  -- Pencocokan salah ditolak (jumlah beda)
  select id into l_int from bank_statement_lines where business_id = b and description = 'BUNGA';
  select id into l_in from journal_lines where business_id = b and account_id = ca and debit = 777.77 limit 1;
  begin perform match_statement_line(l_int, l_in); raise exception 'GAGAL: pencocokan jumlah beda diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  -- Penjaga: tulis langsung ke tabel ditolak (bendera dimatikan; di produksi tiap RPC = transaksi sendiri)
  perform set_config('finora.bank_write', '', true);
  begin update bank_statement_lines set amount = 1 where id = l_int; raise exception 'GAGAL: update langsung diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin insert into bank_reconciliations(business_id, cash_account_id, statement_date, statement_balance, ledger_balance, bank_only, book_only, difference, completed_by)
    values (b, c, d, 0, 0, 0, 0, 0, auth.uid()); raise exception 'GAGAL: insert langsung diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  -- Selesaikan dengan saldo benar
  select * into pv from bank_recon_preview(b, c, d, 0);
  rid := complete_reconciliation(b, c, d, pv.ledger_balance + pv.bank_only - pv.book_only, null);
  if rid is null then raise exception 'GAGAL: rekonsiliasi tidak selesai'; end if;
  -- Baris cocok terkunci: tidak bisa dilepas / dihapus
  select id into l_out from bank_statement_lines where business_id = b and description = 'TRSF KELUAR';
  begin perform unmatch_statement_line(l_out); raise exception 'GAGAL: unmatch pada baris terkunci diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  begin perform delete_statement_line(l_out); raise exception 'GAGAL: hapus pada baris terkunci diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  -- Riwayat tidak bisa diubah/dihapus (bahkan lewat bendera)
  perform set_config('finora.bank_write', '1', true);
  -- Tanpa kebijakan DELETE/UPDATE, RLS membuat perintah mengenai 0 baris (tanpa error); trigger immutable menjadi lapis kedua.
  begin delete from bank_reconciliations where id = rid; exception when others then null; end;
  begin update bank_reconciliations set notes = 'ubah' where id = rid; exception when others then null; end;
  if not exists (select 1 from bank_reconciliations where id = rid and notes is null) then raise exception 'GAGAL: riwayat rekonsiliasi berubah/terhapus'; end if;
  perform set_config('finora.bank_write', '', true);
  -- Tanggal harus lebih baru dari rekonsiliasi terakhir
  begin perform complete_reconciliation(b, c, d, 0, 'x'); raise exception 'GAGAL: tanggal tidak maju diterima';
  exception when others then if sqlerrm like 'GAGAL%' then raise; end if; end;
  -- Jurnal seimbang
  select (select coalesce(sum(debit),0) from journal_lines where business_id = b) = (select coalesce(sum(credit),0) from journal_lines where business_id = b) into ok;
  if not ok then raise exception 'GAGAL: jurnal tidak seimbang'; end if;
  raise exception 'ROLLBACK_OK impor 4, auto-match 2, jurnal biaya admin, residual 0, selisih tanpa catatan ditolak, baris terkunci, riwayat immutable, jurnal seimbang';
end $$;
rollback;
