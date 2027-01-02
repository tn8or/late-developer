#!/usr/bin/env bash
# Smoke-tests a Hugo build in ./public through the Worker, served locally by
# `wrangler dev`. CI runs it once per variant it builds.
#
#   scripts/smoke-test.sh production|staging
#
# Needs wrangler and node on PATH and a built site in ./public.
set -euo pipefail

variant=${1:?usage: smoke-test.sh production|staging}
port=${SMOKE_PORT:-8787}
base="http://127.0.0.1:$port"
log=$(mktemp); body=$(mktemp)

# Empty databases each time, so what ends up in them can be checked.
state=$(mktemp -d)
for database in STATISTICS ERRORS; do
  wrangler d1 migrations apply $database --local --persist-to "$state" >"$log" 2>&1 || { cat "$log"; exit 1; }
done
wrangler dev --persist-to "$state" --ip 127.0.0.1 --port "$port" --show-interactive-dev-session=false >"$log" 2>&1 &
pid=$!
trap 'pkill -P $pid 2>/dev/null || true; kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true; echo "--- wrangler dev log"; cat "$log"' EXIT
ready=
for _ in $(seq 1 60); do
  kill -0 $pid 2>/dev/null || { echo "wrangler dev exited"; exit 1; }
  curl -fsS -o /dev/null "$base/" 2>/dev/null && { ready=1; break; }
  sleep 1
done
[ -n "$ready" ] || { echo "wrangler dev did not answer on $base"; exit 1; }

fail() { echo "FAIL: $*"; exit 1; }

check() { # path, Accept header, expected content type
  local head
  head=$(curl -fsS -D - -o "$body" -H "Accept: $2" "$base$1" | tr -d '\r')
  grep -qi "^content-type: $3" <<<"$head" || fail "$1 [$2] is not $3"
  grep -qi '^vary: .*accept' <<<"$head" || fail "$1 has no Vary: Accept"
  grep -qi '^cache-control: private' <<<"$head" || fail "$1 may end up in a shared cache"
}
echo "Every page as HTML and as Markdown ..."
for path in / /da/ /privacy/ /da/privatliv/; do
  check "$path" "text/markdown" "text/markdown; charset=utf-8"
  grep -q '^# ' "$body" || fail "$path has no Markdown heading"
  curl -fsSI -H "Accept: text/markdown" "$base$path" | grep -qi '^link: <.*>; rel="canonical"' || fail "$path has Markdown without a canonical link"
  check "$path" "text/html,*/*;q=0.8" "text/html"

  # The policy promises no scripts, styles or pictures from others.
  if grep -Eqi '(src|href)="?(https?:)?//[^ >]*\.(js|css|png|jpg|svg|woff2?)|<script>|<iframe' "$body"; then
    fail "$path loads something inline or from another site"
  fi
  # Links and files on the page must exist.
  for link in $(grep -Eo '(src|href)="?/[^" >]*' "$body" | sed -E 's/^(src|href)="?//; s/#.*//' | sort -u); do
    code=$(curl -s -o /dev/null -w '%{http_code}' "$base$link")
    [ "$code" = 200 ] || fail "$path points to $link, which answers $code"
  done
done

echo "No cookies, and the security headers are there ..."
headers=$(curl -fsSI "$base/" | tr -d '\r')
grep -qi "^content-security-policy: default-src 'none'" <<<"$headers" || fail "wrong CSP"
grep -qi '^strict-transport-security:' <<<"$headers" || fail "no HSTS"
if grep -qi '^set-cookie:' <<<"$headers"; then fail "sets a cookie"; fi

echo "Missing pages are 404 ..."
[ "$(curl -s -o /dev/null -w '%{http_code}' "$base/smoke-missing")" = 404 ] || fail "missing page is not 404"

echo "The stylesheet is cached for a year ..."
curl -fsS -o "$body" "$base/"
css=$(grep -Eo -m 1 '/style\.min\.[0-9a-f]+\.css' "$body" | head -n 1)
headers=$(curl -fsSI "$base$css" | tr -d '\r')
grep -qi '^cache-control: public, max-age=31536000, immutable' <<<"$headers" || fail "$css is not immutable"

robots=$(curl -fsS "$base/robots.txt")
if [ "$variant" = staging ]; then
  echo "Staging is not indexable ..."
  if grep -q '^Disallow: /' <<<"$robots"; then fail "robots.txt hides the noindex from crawlers"; fi
  if grep -q '^Sitemap:' <<<"$robots"; then fail "staging has a sitemap in robots.txt"; fi
  grep -Eq '<meta name="?robots"? content="?noindex' "$body" || fail "no noindex on staging"
else
  echo "Production is indexable ..."
  grep -q '^Allow: /$' <<<"$robots" || fail "robots.txt blocks production"
  if grep -q noindex "$body"; then fail "noindex on production"; fi

  echo "Search engines and shared links get what they need ..."
  for path in / /da/ /privacy/ /da/privatliv/; do
    curl -fsS -o "$body" "$base$path"
    for want in 'rel="?canonical"? href="?https://latedeveloper\.dk'"$path"'[" >]' 'hreflang="?en[" ]' 'hreflang="?da[" ]' \
      'hreflang="?x-default' 'name="?description' 'og:title' 'og:description'; do
      grep -Eq "$want" "$body" || fail "$path lacks $want"
    done
    image=$(grep -Eo 'https://latedeveloper\.dk/img/share-[a-z]+\.png' "$body" | head -n 1)
    curl -fsS -o /dev/null "$base${image#https://latedeveloper.dk}" || fail "$path has no sharing picture"
    if [[ $path = / || $path = /da/ ]]; then
      grep -o '<script type="\?application/ld+json"\?>[^<]*' "$body" | sed 's/^[^>]*>//' | node -e '
        const { author } = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        if (author["@id"] !== "https://tommyeriksen.dk/#person") process.exit(1)' || fail "$path does not name its author"
    fi
    lang=en; [[ $path = /da/* ]] && lang=da
    curl -fsS "$base/$lang/sitemap.xml" | grep -q "<loc>https://latedeveloper.dk$path</loc>" || fail "$path is not in the sitemap"
  done
fi

echo "Anonymous statistics ..."
node scripts/statistics-test.mjs "$base" "$state"

echo "Errors people send ..."
node scripts/errors-test.mjs "$base" "$state"

echo "www redirects to the apex, and the front page picks a language ..."
node --input-type=module - <<'JS'
const { default: worker } = await import("./worker/index.js");
const env = { ASSETS: { fetch: async () => new Response("page") } };
const to = async (url) => (await worker.fetch(new Request(url), env)).headers.get("Location");
const got = await to("http://www.latedeveloper.dk/privacy/?a=1");
if (got !== "https://latedeveloper.dk/privacy/?a=1") throw new Error(`www goes to ${got}`);
if (await to("https://latedeveloper.dk/")) throw new Error("the apex should not redirect");
const lands = async (path, language, from) => {
  const headers = { ...(language && { "Accept-Language": language }), ...(from && { "Sec-Fetch-Site": from }) };
  return (await worker.fetch(new Request(`https://latedeveloper.dk${path}`, { headers }), env)).headers.get("Location");
};
for (const [path, language, from, want] of [
  ["/", "da-DK,da;q=0.9,en-US;q=0.8,en;q=0.7", "none", "/da/"],
  ["/?a=1", "da", "cross-site", "/da/?a=1"],
  ["/", "de,da;q=0.8,en;q=0.5", "none", "/da/"],
  ["/", "en-GB,en;q=0.9,da;q=0.8", "none", null],
  ["/", "de", "none", null],
  ["/", "da;q=0", "none", null],
  ["/", "da", "same-origin", null], // picked English on the site
  ["/", "da", null, null],
  ["/", null, null, null], // search engines
  ["/privacy/", "da", "none", null],
]) {
  const got = await lands(path, language, from);
  if (got !== want) throw new Error(`${path} [${language}, ${from}] goes to ${got}, not ${want}`);
}
const robots = async (url) => (await worker.fetch(new Request(url), env)).headers.get("X-Robots-Tag");
if (await robots("https://latedeveloper-staging.x.workers.dev/") !== "noindex") throw new Error("staging can be indexed");
if (await robots("https://latedeveloper.dk/")) throw new Error("the apex has an X-Robots-Tag");
JS
echo "Smoke test passed ($variant)."
