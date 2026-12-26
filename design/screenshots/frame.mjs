// Puts each screen in a phone on a coloured ground, with a caption in English and Danish.
//
//   node design/screenshots/frame.mjs raw framed
//
// raw/<device>/<screen>.png becomes framed/<device>-<language>-<screen>.png. Needs Playwright with Chromium.
import { createRequire } from "node:module";
import { mkdirSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
const { chromium } = createRequire(import.meta.url)("playwright");

// The size of the finished picture, and how round the screen's corners are, as a share of its width.
const DEVICES = {
  // Google Play takes nothing longer than 2:1, so the picture is shorter than the phone.
  android: { width: 1080, height: 1920, corner: 0.1 },
};

const INK = "#23121B";
// In the order they stand in the store. The ground is never the colour of the screen on it.
const SCREENS = {
  "01-found": { en: "Found while you were busy", da: "Fundet, mens du lavede noget andet", ground: "#FF8D78", dodge: "ready" },
  "02-before-and-after": { en: "A gentle polish. Nothing redrawn.", da: "Nænsomt fremkaldt. Intet er tegnet om.", ground: "#FFC629" },
  "03-trip": { en: "Trips you’d forgotten about", da: "Ture, du havde glemt", ground: "#9ADBD3" },
  "04-one-by-one": { en: "Keep it or bin it. You decide.", da: "Gem eller kassér. Du bestemmer.", ground: "#FFB3CB" },
  "05-working": { en: "All on your phone, while it charges", da: "Alt sker på telefonen, mens den lader", ground: "#FFF6EA", dodge: "asleep" },
  "06-saved": { en: "Your original stays as it was", da: "Originalen bliver, som den var", ground: "#2F5BEA", text: "#fff" },
};
const NAMES = Object.keys(SCREENS);

const [raw, out] = process.argv.slice(2);
if (!out) throw new Error("Usage: frame.mjs raw framed");
const site = new URL("../../site/static/", import.meta.url);
const data = (file, type) => `data:${type};base64,${readFileSync(file).toString("base64")}`;
const font = data(new URL("fonts/bagel-fat-one.woff2", site), "font/woff2");

// One strip of film runs through the whole row, so each picture carries on where the last one stopped.
const film = (at, W, H) => {
  const y = (x) => H * 0.62 + Math.sin(((x + at * W) / W) * Math.PI * 0.8) * H * 0.1;
  const step = W / 60;
  let line = "";
  for (let x = -step * 8; x <= W + step * 8; x += step) line += `${line ? "L" : "M"}${x} ${y(x)}`;
  const wide = W * 0.27;
  // The holes start where the last picture's ended.
  const holes = (side) => {
    const gap = W / 20;
    let boxes = "";
    for (let i = -1; i <= 20; i++) {
      const x = (i + 0.5) * gap;
      const lean = (Math.atan2(y(x + 1) - y(x - 1), 2) * 180) / Math.PI;
      boxes += `<rect x="${-gap * 0.24}" y="${side * wide * 0.4 - gap * 0.17}" width="${gap * 0.48}" height="${gap * 0.34}" rx="${gap * 0.08}" transform="translate(${x} ${y(x)}) rotate(${lean})"/>`;
    }
    return boxes;
  };
  return `<svg class="film" viewBox="0 0 ${W} ${H}"><g fill="none">
    <path d="${line}" stroke="${INK}" stroke-width="${wide + W * 0.016}"/><path d="${line}" stroke="#6B3147" stroke-width="${wide}"/></g>
    <g fill="#FFF6EA">${holes(-1)}${holes(1)}</g></svg>`;
};

const page = (screen, device, language, picture) => {
  const { width: W, height: H, corner } = device;
  const { ground, text = INK, dodge, [language]: caption } = screen;
  const at = NAMES.indexOf(screen.name);
  const u = W / 100;
  return `<!doctype html><html lang="${language}"><style>
    @font-face { font-family: Loud; src: url(${font}) }
    * { margin: 0; box-sizing: border-box }
    body { width: ${W}px; height: ${H}px; overflow: hidden; background: ${ground}; position: relative; display: flex; flex-direction: column; align-items: center }
    .film { position: absolute; inset: 0 }
    h1 { position: relative; font: 400 ${9 * u}px/1.08 Loud; color: ${text}; text-align: center; text-wrap: balance; padding: ${6.5 * u}px ${6 * u}px 0; height: ${31 * u}px; display: flex; align-items: center }
    .stage { position: relative; flex: 1; min-height: 0; padding: ${3 * u}px 0 ${7 * u}px }
    .phone { height: 100%; rotate: ${at % 2 ? 1.6 : -1.6}deg; border: ${1.5 * u}px solid ${INK}; border-radius: ${(corner * 64 + 1.5) * u}px; background: ${INK}; box-shadow: ${1.4 * u}px ${1.8 * u}px 0 rgb(35 18 27 / .28); overflow: hidden }
    .phone img { display: block; height: 100% }
    .dodge { position: absolute; width: ${25 * u}px; bottom: ${3 * u}px; ${at % 2 ? "right" : "left"}: ${2.5 * u}px }
  </style>${film(at, W, H)}<h1><span>${caption}</span></h1>
  <div class="stage"><div class="phone"><img src="${picture}"></div></div>
  ${dodge ? `<img class="dodge" src="${data(new URL(`img/dodge-${dodge}.svg`, site), "image/svg+xml")}">` : ""}</html>`;
};

mkdirSync(out, { recursive: true });
const browser = await chromium.launch();
for (const name of readdirSync(raw)) {
  const device = DEVICES[name];
  if (!device) throw new Error(`${name} has no size yet. Add it to DEVICES.`);
  const tab = await browser.newPage({ viewport: { width: device.width, height: device.height } });
  const files = readdirSync(join(raw, name)).filter((file) => file.endsWith(".png")).map((file) => file.slice(0, -4));
  // A screen without a caption, or a caption without its screen, would leave a hole in the store.
  const odd = [...files.filter((file) => !SCREENS[file]), ...NAMES.filter((screen) => !files.includes(screen))];
  if (odd.length) throw new Error(`${name}: these don't match SCREENS: ${odd.join(", ")}`);
  for (const file of files) for (const language of ["en", "da"]) {
    await tab.setContent(page({ ...SCREENS[file], name: file }, device, language, data(join(raw, name, `${file}.png`), "image/png")));
    await tab.evaluate(async () => { await document.fonts.ready; await Promise.all([...document.images].map((image) => image.decode())); });
    const path = join(out, `${name}-${language}-${file}.png`);
    await tab.screenshot({ path });
    console.log(path);
  }
  await tab.close();
}
await browser.close();
