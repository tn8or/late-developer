// Sends errors to the Worker that smoke-test.sh runs, and checks what ends up
// in its local database, and that it is deleted again.
//
//   node scripts/errors-test.mjs http://127.0.0.1:8787 <the folder with its database>
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const url = `${process.argv[2]}/error`;
const { reports } = JSON.parse(readFileSync("../shared-tests/errors.json", "utf8"));
let address = 0;
// Each from its own address, so only the last test meets the limit.
const send = (body, headers = {}) => fetch(url, {
  method: "POST",
  body: typeof body === "string" ? body : JSON.stringify(body),
  headers: { "CF-Connecting-IP": `192.0.2.${++address}`, ...headers },
});
const run = (sql) => JSON.parse(execFileSync("wrangler", ["d1", "execute", "ERRORS", "--local", "--persist-to", process.argv[3], "--json", "--command", sql], { encoding: "utf8" }))[0].results;

const longest = { ...reports[0], text: "\"".repeat(4_000) };
for (const report of [...reports, longest]) assert.equal((await send(report)).status, 204, JSON.stringify(report));

const refused = {
  "not JSON": "hello",
  "null": "null",
  "another version": { version: 2 },
  "an extra field": { name: "abc" },
  "a missing field": { model: undefined },
  "another platform": { platform: "windows" },
  "text as the app's version": { app: "Tuesday" },
  "text as the build": { build: "x" },
  "a number as the build": { build: 136 },
  "no text": { text: "" },
  "too much text": { text: "x".repeat(4_001) },
  "more than one line": { text: "one\ntwo" },
  "letters that aren't plain": { text: "Søren" },
  "a list as the text": { text: ["one"] },
};
for (const [name, body] of Object.entries(refused)) {
  assert.equal((await send(typeof body === "string" ? body : { ...reports[0], ...body })).status, 400, name);
}
assert.equal((await send("x".repeat(25_001))).status, 413);
const get = await fetch(url);
assert.equal(get.status, 405);
assert.equal(get.headers.get("Allow"), "POST");

const today = new Date().toISOString().slice(0, 10);
assert.deepEqual(
  run("SELECT day, platform, model, system, app, build, text FROM errors ORDER BY id"),
  [...reports, longest].map(({ version, ...stored }) => ({ day: today, ...stored })),
);

// Kept for less than 90 days.
run(`UPDATE errors SET day = date('now', '-90 days') WHERE id = 1; UPDATE errors SET day = date('now', '-89 days') WHERE id = 2`);
assert.equal((await fetch(`${process.argv[2]}/cdn-cgi/handler/scheduled`)).status, 200);
assert.deepEqual(run("SELECT id FROM errors ORDER BY id").map(({ id }) => id), [2, 3, 4, 5]);

// 500 a day at most.
run(`WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 497)
  INSERT INTO errors (day, platform, model, system, app, build, text) SELECT date('now'), 'mac', 'm', 's', '1.0', '1', 't' FROM n`);
assert.equal((await send(reports[0])).status, 503);

const flood = [];
for (let i = 0; i < 30; i++) flood.push((await send("hello", { "CF-Connecting-IP": "198.51.100.1" })).status);
assert.ok(flood.includes(429), "a flood is not stopped");
console.log("Errors are stored, deleted in time, and anything else is refused.");
