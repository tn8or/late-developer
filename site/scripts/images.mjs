// Draws the pictures for shared links (static/img/share-*.png) and the icons
// from the site's own drawings. Needs Playwright with Chromium.
//
//   hugo server    (in another terminal)
//   node scripts/images.mjs [http://localhost:1313]
import { createRequire } from "node:module";
import { writeFileSync } from "node:fs";
const { chromium } = createRequire(import.meta.url)("playwright");

const base = process.argv[2] || "http://localhost:1313";
const out = new URL("../static/", import.meta.url).pathname;
const browser = await chromium.launch();

// The darkroom from the front page, with the name and the headline only.
const share = await browser.newPage({ viewport: { width: 1200, height: 630 }, reducedMotion: "reduce" });
for (const [lang, path] of [["en", "/"], ["da", "/da/"]]) {
  await share.goto(base + path);
  await share.addStyleTag({ content: `
    .top, main > :not(.hero), footer, .hero .words > :not(h1) { display: none !important }
    .hero { height: 630px }
    .hero .wrap { height: 630px; max-width: none; padding: 0 0 0 64px; grid-template-columns: 600px 1fr }
    .hero .words { padding: 0 }
    .hero h1 { font-size: 66px }
    .hero h1::before { content: "Late Developer"; display: block; font-size: 34px; margin-bottom: 26px; color: #fff }
    .scene { height: 630px; max-height: none }
    .scene * { animation: none !important }` });
  await share.evaluate(() => document.fonts.ready);
  await share.screenshot({ path: `${out}img/share-${lang}.png` });
}

const icon = async (size, square) => {
  const page = await browser.newPage({ viewport: { width: size, height: size } });
  await page.goto(`${base}/img/icon.svg`);
  // iOS rounds the corners itself and shows transparent ones as black.
  if (square) await page.evaluate(() => document.querySelector("g[clip-path]").removeAttribute("clip-path"));
  const png = await page.screenshot({ omitBackground: true });
  await page.close();
  return png;
};
writeFileSync(`${out}apple-touch-icon.png`, await icon(180, true));

// An .ico file is a 22 byte header followed by the PNG.
const png = await icon(48, false);
const header = Buffer.alloc(22);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(1, 4);
header.writeUInt8(48, 6);
header.writeUInt8(48, 7);
header.writeUInt16LE(1, 10);
header.writeUInt16LE(32, 12);
header.writeUInt32LE(png.length, 14);
header.writeUInt32LE(22, 18);
writeFileSync(`${out}favicon.ico`, Buffer.concat([header, png]));
await browser.close();
