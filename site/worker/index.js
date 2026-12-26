// Serves the Hugo build (./public) as Workers static assets. wrangler.jsonc
// sets run_worker_first, so every request passes through here. Same recipe as
// the other tn8or sites: www to the apex, Markdown on request, and headers.

// A client that asks for text/markdown (and doesn't rule it out with q=0)
// gets the page's index.md instead of index.html.
const WANTS_MARKDOWN = /text\/markdown(?!\s*;\s*q\s*=\s*0(\.0*)?\s*(,|$))/i;

// The privacy policy promises that the site loads nothing from others. This
// is what enforces it, so don't loosen it without changing the policy.
const SECURITY_HEADERS = {
  "Strict-Transport-Security": "max-age=31536000; includeSubDomains",
  "Content-Security-Policy":
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; upgrade-insecure-requests",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
};

// Hugo puts a content hash in the names of the stylesheet and script, so
// browsers may keep them for a year.
const FINGERPRINTED = /\.[0-9a-f]{64}\.(css|js)$/i;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.hostname.startsWith("www.")) {
      url.hostname = url.hostname.slice(4);
      url.protocol = "https:";
      return Response.redirect(url.toString(), 301);
    }

    let response = null;
    if (WANTS_MARKDOWN.test(request.headers.get("Accept") || "")) {
      response = await markdown(request, url, env);
    }
    response ??= await env.ASSETS.fetch(request);
    return withHeaders(response, url);
  },
};

// The Markdown copy of the page at url (/privacy/ → /privacy/index.md), or
// null when there is none, so the request falls back to the HTML or the asset.
async function markdown(request, url, env) {
  const mdUrl = new URL(url);
  mdUrl.pathname = url.pathname.replace(/\/?$/, "/index.md");
  const response = await env.ASSETS.fetch(new Request(mdUrl, request));
  return response.ok || response.status === 304 ? response : null;
}

function withHeaders(original, url) {
  const response = new Response(original.body, original);
  const headers = response.headers;

  const type = headers.get("Content-Type") || "";
  if (/^text\/markdown/i.test(type) && !/charset=/i.test(type)) {
    headers.set("Content-Type", "text/markdown; charset=utf-8");
  }

  // Search engines should list the page, not its Markdown copy.
  if (/^text\/markdown/i.test(type)) {
    const page = url.pathname.replace(/index\.md$/, "").replace(/\/?$/, "/");
    headers.set("Link", `<${url.origin}${page}>; rel="canonical"`);
  }
  // Staging. Covers every file, where the noindex tag only covers the pages.
  if (url.hostname.endsWith(".workers.dev")) {
    headers.set("X-Robots-Tag", "noindex");
  }

  // One URL has both HTML and Markdown, and Cloudflare's cache ignores
  // Vary: Accept, so pages stay out of shared caches.
  headers.append("Vary", "Accept");
  if (/^text\/(html|markdown)/i.test(type)) {
    headers.set("Cache-Control", "private, no-cache");
  } else if (FINGERPRINTED.test(url.pathname) && (response.ok || response.status === 304)) {
    headers.set("Cache-Control", "public, max-age=31536000, immutable");
  }

  for (const [name, value] of Object.entries(SECURITY_HEADERS)) {
    headers.set(name, value);
  }
  return response;
}
