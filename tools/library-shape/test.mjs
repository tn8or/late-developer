// Run by test.sh.
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const [open, closed, state] = process.argv.slice(2);
const good = JSON.parse(readFileSync("example.json", "utf8"));   // made by the app's own code
let address = 0;
// Each from its own address, so only the last test meets the limit.
const send = (to, body, headers = {}) => fetch(to, {
  method: "POST",
  body: typeof body === "string" ? body : JSON.stringify(body),
  headers: { "CF-Connecting-IP": `192.0.2.${++address}`, ...headers },
});
const rows = () => JSON.parse(execFileSync(
  "wrangler", ["d1", "execute", "SHAPES", "--local", "--persist-to", state, "--json", "--command", "SELECT * FROM shapes"], { encoding: "utf8" },
))[0].results;

const response = await send(open, good);
assert.equal(response.status, 204);
assert.equal(response.headers.get("Set-Cookie"), null);

const changed = (change) => { const copy = structuredClone(good); change(copy); return copy; };
const refused = {
  "not JSON": "hello",
  "nothing": "",
  "null": "null",
  "a list": [],
  "an extra field": changed((s) => { s.id = "abc"; }),
  "another platform": changed((s) => { s.platform = "windows"; }),
  "text as the app's version": changed((s) => { s.app = "Tuesday"; }),
  "an extra fact": changed((s) => { s.facts.place = "0-5"; }),
  "a missing fact": changed((s) => { delete s.facts.years; }),
  "an exact number": changed((s) => { s.facts.photos = "2417"; }),
  "a number as a fact": changed((s) => { s.facts.usualPlaces = 2; }),
  "an extra count": changed((s) => { s.counts.months = []; }),
  "a missing count": changed((s) => { delete s.counts.daysByDistance; }),
  "an unknown step": changed((s) => { s.counts.daysByDistance[0].step = "57"; }),
  "an exact count": changed((s) => { s.counts.daysByDistance[0].count = "4"; }),
  "an extra field in a step": changed((s) => { s.counts.daysByDistance[0].day = "2026-12-26"; }),
  "the same step twice": changed((s) => { s.counts.daysByDistance[1] = s.counts.daysByDistance[0]; }),
};
for (const [name, body] of Object.entries(refused)) assert.equal((await send(open, body)).status, 400, name);
assert.equal((await send(open, "x".repeat(20_001))).status, 413);
assert.equal((await fetch(open)).status, 405);
assert.equal((await send(`${open}/other`, good)).status, 404);

const stored = [{ platform: good.platform, app: good.app, facts: JSON.stringify(good.facts), counts: JSON.stringify(good.counts) }];
assert.deepEqual(rows(), stored, "only the one good summary, and nothing about when or from where");

const flood = [];
for (let i = 0; i < 30; i++) flood.push((await send(open, "hello", { "CF-Connecting-IP": "198.51.100.1" })).status);
assert.ok(flood.includes(429), "a flood is not stopped");

await fetch(`${open}/__scheduled`);
assert.deepEqual(rows(), stored, "nothing is deleted before the time is up");
assert.equal((await send(closed, good)).status, 410);
await fetch(`${closed}/__scheduled`);
assert.deepEqual(rows(), [], "everything is deleted when the time is up");
console.log("One summary is stored, everything else is refused, and it empties itself.");
