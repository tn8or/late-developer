# latedeveloper.dk

The website and the privacy policy. Hugo, served by a Cloudflare Worker with static assets, the same recipe as the other tn8or sites, such as [tommyeriksen](https://github.com/tn8or/tommyeriksen). It has its own layouts and no theme.

| What | Where |
| --- | --- |
| Text on the front page | `content/en/_index.md`, `content/da/_index.md` |
| Privacy policy | `content/en/privacy.md`, `content/da/privacy.md` |
| Title and text in search results | `page_title` and `description` in the same files |
| Pictures for shared links, and icons | `scripts/images.mjs` draws them. Run it again if the headline or the icon changes |
| Headers, Markdown on request, redirects | `worker/index.js` |

See it locally with `hugo server`. To run it through the Worker, build with `hugo --minify` and run `scripts/smoke-test.sh production`.

## Rules
- **The policy must match the app.** If the app starts doing something new with data, change both languages and their `date` before that version is released. Face recognition and sync are described as coming later. Move them when they ship.
- **The policy says that nothing in the app reports back to others.** Check every library against that before adding it. Google's ML Kit, for one, [sends usage data to Google](https://developers.google.com/ml-kit/android-data-disclosure).
- **Nothing from others on the site.** No cookies, statistics, visitor logs or outside fonts and scripts. The Worker's security policy blocks them, and the smoke test checks for them. That includes Cloudflare Web Analytics, which the other sites use.
- **The front page picks a language.** A browser that prefers Danish to English is sent from `/` to `/da/`. Other pages never do that, and a link on the site always opens the language it points to. The Worker does it without cookies, so keep it that way.
- Dodge is a drawing from the UI sketches (LATE-2). The photos are made by `design/photos`, which also lists where they come from and who owns them. The fonts are under the SIL Open Font License, see `static/fonts`.

## Deploy
`.github/workflows/site.yml` builds and tests every PR that touches the site. A merge to `main` deploys the Workers `latedeveloper` and `latedeveloper-staging`. A manual run on another branch deploys it to staging.

The token `CLOUDFLARE_API_TOKEN` lives in two GitHub environments: `cloudflare` (main only) and `cloudflare-staging` (any branch, needs Tommy's approval).

Staging is on workers.dev, open to anyone with the address but kept out of search engines with `noindex`. Its robots.txt must let crawlers in, or they never see that. A deploy doesn't put the site on the real domain. That is set up in Cloudflare:

- `latedeveloper.dk` and `www.latedeveloper.dk` are Workers Custom Domains on `latedeveloper`. The Worker sends `www` to the apex.
- `late-developer.dk` has its own zone, `AAAA 100::` with the proxy on, and a redirect rule to `latedeveloper.dk`.

The site went live on 2026-12-26. Tommy approves changes to the text before they are merged.
