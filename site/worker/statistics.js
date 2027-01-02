// Receives the apps' anonymous statistics. The privacy policy says what a
// report holds and that only weekly totals are stored, so don't accept or
// store anything more without changing the policy first.
// ../shared-tests/statistics.json holds reports that the apps send.
import { answer, APP_VERSION, hasOnly, PLATFORMS, receive } from "./requests.js";

const ONE_OF = {
  style: ["muted", "warm", "cool", "mono", "vivid"],
  light: ["darker", "little", "some", "much"],
  colour: ["little", "some", "much"],
  crop: ["none", "little", "much", "undone"],
  series: [true, false],
  kept: [true, false],
};
const FIELDS = [...Object.keys(ONE_OF), "count"];
// One of each possible line is 960.
const MOST_LINES = Object.values(ONE_OF).reduce((product, values) => product * values.length, 1);
const MOST_PHOTOS = 10_000;
// The longest possible report is about 102,000.
const MOST_BYTES = 150_000;

export async function receiveStatistics(request, env) {
  const { report, refusal } = await receive(request, env.STATISTICS_LIMIT, MOST_BYTES);
  if (refusal) return refusal;
  if (!isReport(report)) return answer(400);

  const week = monday(new Date());
  const { platform, app, edits } = report;
  // Both or neither.
  await env.STATISTICS.batch([
    env.STATISTICS.prepare(
      "INSERT INTO reports (week, platform, app, count) VALUES (?1, ?2, ?3, 1) ON CONFLICT DO UPDATE SET count = count + 1",
    ).bind(week, platform, app),
    // One statement for all the lines. WHERE true keeps SQLite from reading ON CONFLICT as part of a join.
    env.STATISTICS.prepare(
      `INSERT INTO edits (week, platform, app, style, light, colour, crop, series, kept, count)
       SELECT ?1, ?2, ?3, value ->> 'style', value ->> 'light', value ->> 'colour', value ->> 'crop',
         value ->> 'series', value ->> 'kept', value ->> 'count' FROM json_each(?4) WHERE true
       ON CONFLICT DO UPDATE SET count = count + excluded.count`,
    ).bind(week, platform, app, JSON.stringify(edits)),
  ]);
  return answer(204);
}

function isReport(report) {
  return hasOnly(report, ["version", "platform", "app", "edits"])
    && report.version === 1
    && PLATFORMS.includes(report.platform)
    && typeof report.app === "string" && APP_VERSION.test(report.app)
    && Array.isArray(report.edits) && report.edits.length > 0 && report.edits.length <= MOST_LINES
    && report.edits.every(isEdit);
}

function isEdit(edit) {
  return hasOnly(edit, FIELDS)
    && Object.entries(ONE_OF).every(([field, values]) => values.includes(edit[field]))
    && Number.isInteger(edit.count) && edit.count > 0 && edit.count <= MOST_PHOTOS;
}

// The Monday of the week in UTC, such as 2026-12-21.
function monday(date) {
  const day = new Date(date);
  day.setUTCDate(day.getUTCDate() - ((day.getUTCDay() + 6) % 7));
  return day.toISOString().slice(0, 10);
}
