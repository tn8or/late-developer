// What the two receivers share: the apps' anonymous statistics and the errors people send.
export const PLATFORMS = ["iphone", "ipad", "mac", "android"];
export const APP_VERSION = /^\d{1,3}(\.\d{1,3}){1,2}$/;

export const answer = (status, headers = {}) => new Response(null, { status, headers: { "Cache-Control": "no-store", ...headers } });

// Gives the JSON in a POST of at most `bytes`, or the answer to refuse it with.
// The address is only used to stop floods, in a count that lasts a minute.
export async function receive(request, limit, bytes) {
  if (request.method !== "POST") return { refusal: answer(405, { Allow: "POST" }) };
  const { success } = await limit.limit({ key: request.headers.get("CF-Connecting-IP") || "" });
  if (!success) return { refusal: answer(429) };
  const text = await readAtMost(request, bytes);
  if (text === null) return { refusal: answer(413) };
  try {
    return { report: JSON.parse(text) };
  } catch {
    return { refusal: answer(400) };
  }
}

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

// Exactly these fields. An unknown one is refused, not ignored, so an app that
// sends more than the policy says fails its first test against this.
export function hasOnly(value, fields) {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    && Object.keys(value).length === fields.length && fields.every((field) => Object.hasOwn(value, field));
}
