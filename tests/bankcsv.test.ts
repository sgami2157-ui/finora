import test from "node:test";
import assert from "node:assert/strict";
import { parseBankCsv, parseNumber, parseDate } from "../src/lib/bank-csv.ts";

test("angka format Indonesia dan internasional", () => {
  assert.equal(parseNumber("1.500.000"), 1500000);
  assert.equal(parseNumber("1.500.000,50"), 1500000.5);
  assert.equal(parseNumber("1,500,000.25"), 1500000.25);
  assert.equal(parseNumber("Rp 6.500"), 6500);
  assert.equal(parseNumber("(6.500)"), -6500);
  assert.equal(parseNumber("-6500"), -6500);
  assert.equal(parseNumber("1234,5"), 1234.5);
  assert.equal(parseNumber("abc"), null);
  assert.equal(parseNumber("1.2.3"), null);
});
test("tanggal beberapa format dan validasi", () => {
  assert.equal(parseDate("2026-11-30"), "2026-11-30");
  assert.equal(parseDate("30/11/2026"), "2026-11-30");
  assert.equal(parseDate("30-11-26"), "2026-11-30");
  assert.equal(parseDate("31/02/2026"), null);
  assert.equal(parseDate("kemarin"), null);
});
test("kolom debit/kredit terpisah, pemisah titik koma", () => {
  const r = parseBankCsv("Tanggal;Keterangan;Debit;Kredit\n01/12/2026;TRSF MASUK;;1.000.000\n02/12/2026;BIAYA ADMIN;6.500;\n");
  assert.deepEqual(r.errors, []);
  assert.deepEqual(r.rows.map((x) => x.amount), [1000000, -6500]);
  assert.equal(r.rows[0].date, "2026-12-01");
});
test("satu kolom jumlah bertanda + referensi + kutip", () => {
  const r = parseBankCsv('Date,Description,Reference,Amount\n2026-12-01,"Bayar, supplier",R9,-250000\n2026-12-02,Setoran,,500000');
  assert.deepEqual(r.errors, []);
  assert.equal(r.rows[0].description, "Bayar, supplier");
  assert.equal(r.rows[0].reference, "R9");
  assert.deepEqual(r.rows.map((x) => x.amount), [-250000, 500000]);
});
test("akhiran DB/CR dan kolom tipe", () => {
  const a = parseBankCsv("Tanggal,Keterangan,Jumlah\n01/12/2026,A,\"1.000,00 DB\"\n02/12/2026,B,\"2.000,00 CR\"");
  assert.deepEqual(a.rows.map((x) => x.amount), [-1000, 2000]);
  const b = parseBankCsv("Tanggal,Keterangan,Jumlah,DB/CR\n01/12/2026,A,1000,DB\n02/12/2026,B,2000,CR");
  assert.deepEqual(b.rows.map((x) => x.amount), [-1000, 2000]);
});
test("baris salah dilaporkan, bukan ditelan; nol dilewati", () => {
  const r = parseBankCsv("Tanggal,Keterangan,Jumlah\nxx,A,100\n01/12/2026,B,abc\n01/12/2026,C,0\n01/12/2026,D,5");
  assert.equal(r.errors.length, 2);
  assert.equal(r.skipped, 1);
  assert.equal(r.rows.length, 1);
});
test("judul kolom tidak lengkap ditolak", () => {
  assert.ok(parseBankCsv("Foo,Bar\n1,2").errors.length >= 1);
  assert.equal(parseBankCsv("").errors.length, 1);
});
