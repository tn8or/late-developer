// Receives an error that someone has chosen to send from the app. The privacy
// policy says what it holds and that it is gone after 90 days, so don't accept
// more or keep it longer without changing the policy first.
// ../shared-tests/errors.json holds reports that the apps send.
import { answer, APP_VERSION, hasOnly, PLATFORMS, receive } from "./requests.js";

// The apps replace anything else before they send.
const plain = (most) => new RegExp(`^[\\x20-\\x7e]{1,${most}}$`);
const FIELDS = {
  version: (value) => value === 1,
  platform: (value) => PLATFORMS.includes(value),
  model: text(plain(60)),
  system: text(plain(40)),
  app: text(APP_VERSION),
  build: text(/^\d{1,9}$/),
  text: text(plain(4_000)),
};
// Every character in the text may be written as six, such as \u0022.
const MOST_BYTES = 25_000;
// Nobody reads more in a day, and a flood must not use up what the statistics need.
const MOST_A_DAY = 500;
const DAYS_KEPT = 90;

export async function receiveError(request, env) {
  const { report, refusal } = await receive(request, env.ERRORS_LIMIT, MOST_BYTES);
  if (refusal) return refusal;
  if (!hasOnly(report, Object.keys(FIELDS)) || !Object.entries(FIELDS).every(([field, fits]) => fits(report[field]))) return answer(400);

  const { platform, model, system, app, build } = report;
  const { meta } = await env.ERRORS.prepare(
    `INSERT INTO errors (day, platform, model, system, app, build, text)
     SELECT date('now'), ?1, ?2, ?3, ?4, ?5, ?6 WHERE (SELECT count(*) FROM errors WHERE day = date('now')) < ${MOST_A_DAY}`,
  ).bind(platform, model, system, app, build, report.text).run();
  return answer(meta.changes > 0 ? 204 : 503);
}

// Runs once a day, see wrangler.jsonc.
export async function deleteOldErrors(env) {
  await env.ERRORS.prepare(`DELETE FROM errors WHERE day <= date('now', '-${DAYS_KEPT} days')`).run();
}

function text(pattern) {
  return (value) => typeof value === "string" && pattern.test(value);
}
