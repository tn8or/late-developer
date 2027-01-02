# latedeveloper.dk

The website and the privacy policy. Hugo, served by a Cloudflare Worker with static assets, the same recipe as the other tn8or sites, such as [tommyeriksen](https://github.com/tn8or/tommyeriksen). It has its own layouts and no theme.

| What | Where |
| --- | --- |
| Text on the front page | `content/en/_index.md`, `content/da/_index.md` |
| Privacy policy | `content/en/privacy.md`, `content/da/privacy.md` |
| Title and text in search results | `page_title` and `description` in the same files |
| Pictures for shared links, and icons | `scripts/images.mjs` draws them. Run it again if the headline or the icon changes |
| Headers, Markdown on request, redirects | `worker/index.js` |
| The apps' anonymous statistics | `worker/statistics.js`, and the tables in `migrations/` |
| Errors people send from the app | `worker/errors.js`, and the table in `migrations-errors/` |

See it locally with `hugo server`. To run it through the Worker, build with `hugo --minify` and run `scripts/smoke-test.sh production`.

## Rules
- **The policy must match the app.** If the app starts doing something new with data, change both languages and their `date` before that version is released. It doesn't mention sharing between devices, because that isn't built.
- **The policy says that nothing in the app reports back to others,** and that we only get anonymous statistics from people who say yes, and the errors they send themselves. Check every library against that before adding it. Google's ML Kit, for one, [sends usage data to Google](https://developers.google.com/ml-kit/android-data-disclosure).
- **Nothing from others on the site.** No cookies, statistics, visitor logs or outside fonts and scripts. The Worker's security policy blocks them, and the smoke test checks for them. That includes Cloudflare Web Analytics, which the other sites use.
- **The front page picks a language.** A browser that prefers Danish to English is sent from `/` to `/da/`. Other pages never do that, and a link on the site always opens the language it points to. The Worker does it without cookies, so keep it that way.
- Dodge is a drawing from the UI sketches (LATE-2). The photos are made by `design/photos`, which also lists where they come from and who owns them. The fonts are under the SIL Open Font License, see `static/fonts`.

## Anonymous statistics
People who say yes in the app send a small report about once a week to `POST /statistics`. What it holds is pinned down in `shared-tests/statistics.json`, which the apps check too, and the Worker refuses anything else. A new field needs a new policy first.

Reports are added to weekly totals and not stored one by one. No IP address is stored, and Workers Logs stay off. The totals are in the D1 databases `latedeveloper-statistics` and `latedeveloper-statistics-staging`, created by `scripts/setup-databases.sh` with the EU as jurisdiction, which can't be changed later. On Cloudflare's free plan there is room for 100,000 written rows a day, one for each line in a report and one for the report itself. Beyond that the apps get an error and try again another day. Changes to the tables go in `migrations/` and are applied by hand before the deploy, because the deploy token can't touch databases:

```
wrangler d1 migrations apply STATISTICS --remote
wrangler d1 migrations apply STATISTICS --remote --env staging
```

What people keep and bin in each style:

```
wrangler d1 execute STATISTICS --remote --command "SELECT style, sum(count) AS photos, round(100.0 * sum(count * kept) / sum(count)) AS kept_percent FROM edits GROUP BY style"
```

## Errors people send
When something goes wrong, people can press a button in the app that sends the newest error to `POST /error`. They see all of it first. What it holds is pinned down in `shared-tests/errors.json`, and a new field needs a new policy first.

They are stored one by one in the D1 databases `latedeveloper-errors` and `latedeveloper-errors-staging`, made by the same script. Every night the Worker deletes those that are 90 days old, as the policy promises. At most 500 a day are taken in. Apply changes to the table like those above, with `ERRORS` instead of `STATISTICS`.

The newest ones:

```
wrangler d1 execute ERRORS --remote --command "SELECT day, model, system, app, build, text FROM errors ORDER BY id DESC LIMIT 20"
```

## Deploy
`.github/workflows/site.yml` builds and tests every PR that touches the site. A merge to `main` deploys the Workers `latedeveloper` and `latedeveloper-staging`. A manual run on another branch deploys it to staging.

The token `CLOUDFLARE_API_TOKEN` lives in two GitHub environments: `cloudflare` (main only) and `cloudflare-staging` (any branch, needs Tommy's approval).

Staging is on workers.dev, open to anyone with the address but kept out of search engines with `noindex`. Its robots.txt must let crawlers in, or they never see that. A deploy doesn't put the site on the real domain. That is set up in Cloudflare:

- `latedeveloper.dk` and `www.latedeveloper.dk` are Workers Custom Domains on `latedeveloper`. The Worker sends `www` to the apex.
- `late-developer.dk` has its own zone, `AAAA 100::` with the proxy on, and a redirect rule to `latedeveloper.dk`.

The site went live on 2026-12-26. Tommy approves changes to the text before they are merged.
