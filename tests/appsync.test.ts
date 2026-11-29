import test from "node:test";
import assert from "node:assert/strict";
import { isOutdated, parseServerVersion } from "../src/lib/app-sync.ts";

test("build sama dan versi sama: tidak usang", () => assert.equal(isOutdated({ version: "2.4.0", build: "abc1234" }, { version: "2.4.0", build: "abc1234" }), false));
test("build berbeda: usang", () => assert.equal(isOutdated({ version: "2.4.0", build: "abc1234" }, { version: "2.4.0", build: "def5678" }), true));
test("versi berbeda: usang", () => assert.equal(isOutdated({ version: "2.3.0", build: "abc1234" }, { version: "2.4.0", build: "abc1234" }), true));
test("server tidak terjangkau: tidak dianggap usang", () => assert.equal(isOutdated({ version: "2.4.0", build: "abc1234" }, null), false));
test("build dev hanya dibandingkan lewat versi", () => {
  assert.equal(isOutdated({ version: "2.4.0", build: "dev" }, { version: "2.4.0", build: "def5678" }), false);
  assert.equal(isOutdated({ version: "2.3.0", build: "dev" }, { version: "2.4.0", build: "def5678" }), true);
});
test("parseServerVersion menolak bentuk salah", () => {
  assert.equal(parseServerVersion(null), null);
  assert.equal(parseServerVersion({ version: 2 }), null);
  assert.deepEqual(parseServerVersion({ version: "2.4.0", build: "x" }), { version: "2.4.0", build: "x" });
});
