-- 0020: koreksi data satu kali (13 Des 2026) untuk INV-202612-025A8C (Rp 36.000, bisnis Warung Dua Saudara).
-- Masalah: empat jurnal pembalik (REV-, REV-PAY-, dan pembalikan-atas-pembalikan keduanya) bertanggal 2026-12-12, SEBELUM jurnal asli
-- (2026-12-13), akibat bug CURRENT_DATE/UTC pada reverse_journal_entry (diperbaiki di 0019).
-- Koreksi: tanggal keempatnya diubah ke 2026-12-13. Debit/kredit, nomor, status, dan saldo total TIDAK berubah (tiap pasangan saling meniadakan).
-- Jurnal posted dilindungi trigger, jadi trigger dimatikan hanya di dalam transaksi ini dan dinyalakan lagi; write_audit mencatat perubahan.
do $$
declare
  b constant uuid := 'e08735a6-e4da-460c-bb31-31b394f47490';
  nums constant text[] := array['REV-JU-INV-202612-025A8C','REV-PAY-20261213-a6bb8b','REV-REV-PAY-20261213-a6bb8b','REV-REV-JU-INV-202612-025A8C'];
  n int; before_ numeric; after_ numeric;
begin
  if (select count(*) from journal_entries where business_id = b and number = any(nums) and entry_date = date '2026-12-12') <> 4 then
    raise notice 'Koreksi 0020 dilewati: keempat jurnal tidak ditemukan dengan tanggal 2026-12-12 (data berbeda atau sudah dikoreksi).';
    return;
  end if;
  select coalesce(sum(abs(l.debit - l.credit)), 0) into before_ from journal_lines l join journal_entries e on e.id = l.entry_id where e.business_id = b and e.number = any(nums);
  alter table journal_entries disable trigger trg_guard_journal_entry;
  update journal_entries set entry_date = date '2026-12-13' where business_id = b and number = any(nums) and entry_date = date '2026-12-12';
  get diagnostics n = row_count;
  alter table journal_entries enable trigger trg_guard_journal_entry;
  if n <> 4 then raise exception 'Koreksi 0020 dibatalkan: % baris berubah (harus 4)', n; end if;
  select coalesce(sum(abs(l.debit - l.credit)), 0) into after_ from journal_lines l join journal_entries e on e.id = l.entry_id where e.business_id = b and e.number = any(nums);
  if before_ <> after_ then raise exception 'Koreksi 0020 dibatalkan: nilai jurnal berubah'; end if;
end $$;
