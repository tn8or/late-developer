# latedeveloper.dk

The website and the privacy policy. Plain HTML and CSS, no build step. Not live yet (LATE-4).

| Page | English | Danish |
| --- | --- | --- |
| Front page | `public/index.html` | `public/da/index.html` |
| Privacy policy | `public/privacy.html` | `public/da/privatliv.html` |

See it locally with `npx wrangler dev` in this folder.

## Rules
- **The policy must match the app.** If the app starts doing something new with data, change both language versions and the date in them before that version is released. Face recognition and sync are described as coming later. Move them when they ship.
- **The policy says that nothing in the app reports back to others.** Check every library against that before adding it. Google's ML Kit, for one, [sends usage data to Google](https://developers.google.com/ml-kit/android-data-disclosure).
- **Nothing from others on the site.** No cookies, statistics or outside fonts and scripts. `public/_headers` makes the browser refuse them.
- Dodge and the cabin photo are drawings from the UI sketches (LATE-2). The fonts are under the SIL Open Font License, see `public/fonts`.

## Going live
`wrangler.jsonc` has no domains and `workers.dev` is off, so a deploy doesn't publish anything by itself. Before it goes live:
1. Tommy has approved the text.
2. `hej@latedeveloper.dk` receives mail. Both the site and the policy point to it.
3. `latedeveloper.dk` is added as a custom domain, and `late-developer.dk` and the `www` addresses redirect to it.
