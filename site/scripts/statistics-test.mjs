// Sends reports to the Worker that smoke-test.sh runs, and checks what ends up
// in its local database.
//
//   node scripts/statistics-test.mjs http://127.0.0.1:8787 <the folder with its database>
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const url = `${process.argv[2]}/statistics`;
const { reports } = JSON.parse(readFileSync("../shared-tests/statistics.json", "utf8"));
let address = 0;
// Each from its own address, so only the last test meets the limit.
const send = (body, headers = {}) => fetch(url, {
  method: "POST",
  body: typeof body === "string" ? body : JSON.stringify(body),
  headers: { "CF-Connecting-IP": `192.0.2.${++address}`, ...headers },
});
const rows = (sql) => JSON.parse(execFileSync("wrangler", ["d1", "execute", "STATISTICS", "--local", "--persist-to", process.argv[3], "--json", "--command", sql], { encoding: "utf8" }))[0].results;

for (const report of [...reports, reports[1]]) {
  const response = await send(report);
  assert.equal(response.status, 204, JSON.stringify(report));
  assert.equal(response.headers.get("Set-Cookie"), null);
}

const [good] = reports;
const changed = (change) => { const copy = structuredClone(good); change(copy, copy.edits[0]); return copy; };
const refused = {
  "not JSON": "hello",
  "nothing": "",
  "a list": [],
  "null": "null",
  "another version": changed((r) => { r.version = 2; }),
  "an extra field": changed((r) => { r.id = "abc"; }),
  "a missing field": changed((r) => { delete r.app; }),
  "another platform": changed((r) => { r.platform = "windows"; }),
  "text as the app's version": changed((r) => { r.app = "Tuesday"; }),
  "no edits": changed((r) => { r.edits = []; }),
  "too many edits": changed((r, e) => { r.edits = Array(961).fill(e); }),
  "an extra field in an edit": changed((_, e) => { e.taken = "2026-12-26"; }),
  "a missing field in an edit": changed((_, e) => { delete e.crop; }),
  "an unknown style": changed((_, e) => { e.style = "neon"; }),
  "a number for true": changed((_, e) => { e.kept = 1; }),
  "no photos": changed((_, e) => { e.count = 0; }),
  "half a photo": changed((_, e) => { e.count = 0.5; }),
  "text as the count": changed((_, e) => { e.count = "1"; }),
  "far too many photos": changed((_, e) => { e.count = 10_001; }),
};
for (const [name, body] of Object.entries(refused)) assert.equal((await send(body)).status, 400, name);
assert.equal((await send("x".repeat(150_001))).status, 413);
const get = await fetch(url);
assert.equal(get.status, 405);
assert.equal(get.headers.get("Allow"), "POST");

const now = new Date();
now.setUTCDate(now.getUTCDate() - ((now.getUTCDay() + 6) % 7));
const week = now.toISOString().slice(0, 10);
assert.deepEqual(rows("SELECT * FROM reports ORDER BY platform"), [
  { week, platform: "android", app: "0.1", count: 1 },
  { week, platform: "ipad", app: "1.0", count: 1 },
  { week, platform: "iphone", app: "1.0", count: 1 },
  { week, platform: "mac", app: "1.2.3", count: 2 },
]);
const times = { android: 1, ipad: 1, iphone: 1, mac: 2 };
const byKey = (a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b));
assert.deepEqual(
  rows("SELECT platform, app, style, light, colour, crop, series, kept, count FROM edits").sort(byKey),
  reports.flatMap(({ platform, app, edits }) => edits.map((edit) => (
    { platform, app, ...edit, series: Number(edit.series), kept: Number(edit.kept), count: edit.count * times[platform] }
  ))).sort(byKey),
);

const flood = [];
for (let i = 0; i < 30; i++) flood.push((await send("hello", { "CF-Connecting-IP": "198.51.100.1" })).status);
assert.ok(flood.includes(429), "a flood is not stopped");
console.log("Statistics are counted, and anything else is refused.");
