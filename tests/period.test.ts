import test from "node:test";
import assert from "node:assert/strict";
import { addDays, detectMode, isIsoDate, monthBounds, periodLabel, presets, resolveRange } from "../src/lib/period.ts";

test("tanggal valid dan tidak valid", () => {
  assert.equal(isIsoDate("2026-02-28"), true);
  assert.equal(isIsoDate("2026-02-30"), false);
  assert.equal(isIsoDate("26-1-1"), false);
  assert.equal(isIsoDate(undefined), false);
});
test("addDays melewati batas bulan dan tahun", () => {
  assert.equal(addDays("2026-12-31", 1), "2027-01-01");
  assert.equal(addDays("2026-03-01", -1), "2026-02-28");
  assert.equal(addDays("2028-03-01", -1), "2028-02-29");
});
test("batas bulan termasuk Februari kabisat", () => {
  assert.deepEqual(monthBounds("2026-12"), { from: "2026-12-01", to: "2026-12-31" });
  assert.deepEqual(monthBounds("2028-02"), { from: "2028-02-01", to: "2028-02-29" });
  assert.equal(monthBounds("2026-13"), null);
});
test("preset: hari ini, kemarin, bulan lalu melewati pergantian tahun", () => {
  const p = Object.fromEntries(presets("2027-01-01").map((x) => [x.key, x]));
  assert.deepEqual([p.today.from, p.today.to], ["2027-01-01", "2027-01-01"]);
  assert.deepEqual([p.yesterday.from, p.yesterday.to], ["2026-12-31", "2026-12-31"]);
  assert.deepEqual([p.prevmonth.from, p.prevmonth.to], ["2026-12-01", "2026-12-31"]);
  assert.deepEqual([p.month.from, p.month.to], ["2027-01-01", "2027-01-31"]);
  assert.deepEqual([p.year.from, p.year.to], ["2027-01-01", "2027-12-31"]);
});
test("resolveRange: valid, terbalik ditukar, rusak → bawaan, satu tanggal = satu hari", () => {
  const def = { from: "2026-12-01", to: "2026-12-31" };
  assert.deepEqual(resolveRange("2026-12-05", "2026-12-06", def), { from: "2026-12-05", to: "2026-12-06" });
  assert.deepEqual(resolveRange("2026-12-09", "2026-12-02", def), { from: "2026-12-02", to: "2026-12-09" });
  assert.deepEqual(resolveRange("abc", "xyz", def), def);
  assert.deepEqual(resolveRange(undefined, undefined, def), def);
  assert.deepEqual(resolveRange("2026-12-05", undefined, def), { from: "2026-12-05", to: "2026-12-05" });
});
test("deteksi mode dan label", () => {
  assert.equal(detectMode("2026-12-06", "2026-12-06"), "day");
  assert.equal(detectMode("2026-11-01", "2026-11-30"), "month");
  assert.equal(detectMode("2026-11-02", "2026-11-30"), "range");
  assert.equal(periodLabel("2026-12-06", "2026-12-06"), "6 Des 2026");
  assert.equal(periodLabel("2026-11-01", "2026-11-30"), "November 2026");
  assert.equal(periodLabel("2026-12-01", "2026-12-06"), "1 Des 2026 – 6 Des 2026");
});
