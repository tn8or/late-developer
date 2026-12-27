// Receives the summaries of photo libraries that testers send, for a short time (LATE-83, removed in LATE-84).
// Not part of the website. Stores the summary, and neither when it came nor from which address.
import ANSWERS from "./answers.json";

const PLATFORMS = ["iphone", "mac"];
const APP_VERSION = /^\d{1,3}(\.\d{1,3}){1,2}$/;
// The longest possible summary is well under half of this.
const MOST_BYTES = 20_000;

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/") return answer(404);
    if (request.method !== "POST") return answer(405, { Allow: "POST" });
    if (isOver(env)) return answer(410);

    // The address is only used to stop floods, in a count that lasts a minute.
    const { success } = await env.LIMIT.limit({ key: request.headers.get("CF-Connecting-IP") || "" });
    if (!success) return answer(429);

    const text = await readAtMost(request, MOST_BYTES);
    if (text === null) return answer(413);
    let shape;
    try {
      shape = JSON.parse(text);
    } catch {
      return answer(400);
    }
    if (!isShape(shape)) return answer(400);

    const { platform, app, facts, counts } = shape;
    await env.SHAPES.prepare("INSERT INTO shapes (platform, app, facts, counts) VALUES (?1, ?2, ?3, ?4)")
      .bind(platform, app, JSON.stringify(facts), JSON.stringify(counts)).run();
    return answer(204);
  },

  // Once a day. When the time is up it empties the database, also if nobody remembers to delete it.
  async scheduled(_, env) {
    if (isOver(env)) await env.SHAPES.prepare("DELETE FROM shapes").run();
  },
};

const isOver = (env) => Date.now() >= Date.parse(env.CLOSES);

const answer = (status, headers = {}) => new Response(null, { status, headers: { "Cache-Control": "no-store", ...headers } });

// Null if there is more. Content-Length may be missing or wrong, so this counts.
async function readAtMost(request, bytes) {
  const decoder = new TextDecoder();
  let text = "";
  let read = 0;
  for await (const chunk of request.body ?? []) {
    read += chunk.byteLength;
    if (read > bytes) return null;
    text += decoder.decode(chunk, { stream: true });
  }
  return text + decoder.decode();
}

// Exactly these fields and answers. An unknown one is refused, not ignored.
function isShape(shape) {
  return hasOnly(shape, ["version", "platform", "app", "facts", "counts"])
    && shape.version === 1
    && PLATFORMS.includes(shape.platform)
    && typeof shape.app === "string" && APP_VERSION.test(shape.app)
    && hasOnly(shape.facts, Object.keys(ANSWERS.facts))
    && Object.entries(ANSWERS.facts).every(([fact, answers]) => answers.includes(shape.facts[fact]))
    && hasOnly(shape.counts, Object.keys(ANSWERS.counts))
    && Object.entries(ANSWERS.counts).every(([count, steps]) => areSteps(shape.counts[count], steps));
}

function areSteps(list, steps) {
  return Array.isArray(list) && list.length <= steps.length
    && list.every((one) => hasOnly(one, ["step", "count"]) && steps.includes(one.step) && ANSWERS.amounts.all.includes(one.count))
    && new Set(list.map(({ step }) => step)).size === list.length;
}

function hasOnly(value, fields) {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    && Object.keys(value).length === fields.length && fields.every((field) => Object.hasOwn(value, field));
}
