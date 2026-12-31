// Puts each screen in a phone on a coloured ground, with a caption in English and Danish.
//
//   node design/screenshots/frame.mjs raw framed
//
// raw/<device>/<language>/<screen>.png becomes framed/<device>-<language>-<screen>.png. Needs Playwright with Chromium.
import { createRequire } from "node:module";
import { existsSync, mkdirSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
const { chromium } = createRequire(import.meta.url)("playwright");

// The size of the finished picture, and how round the screen's corners are, as a share of its width.
const DEVICES = {
  // Google Play takes nothing longer than 2:1, so the picture is shorter than the phone.
  android: { width: 1080, height: 1920, corner: 0.1 },
  // The large iPhone. The App Store asks for the medium one too, and scales these for the rest.
  iphone: { width: 1320, height: 2868, corner: 0.14, hasIsland: true },
  "iphone-medium": { width: 1206, height: 2622, corner: 0.14, hasIsland: true, raw: "iphone" },
  ipad: { width: 2064, height: 2752, corner: 0.03, isTablet: true },
  // The window beside the caption, as it isn't shaped like a screen.
  mac: { width: 2880, height: 1800, corner: 0.045, isWide: true },
};

const INK = "#23121B";
// In the order they stand in the store. The ground is never the colour of the screen on it.
const SCREENS = {
  "01-found": { en: "Found this while<br>you were busy", da: "Fandt det her, mens<br>du havde travlt", ground: "#FF8D78" },
  "02-before-and-after": { en: "A bit of a polish.<br>Nothing dramatic.", da: "Lige pudset af.<br>Ikke noget drama.", ground: "#FFC629" },
  "03-trip": { en: "The trip you never<br>got back to", da: "Turen, du aldrig<br>fik kigget på", ground: "#9ADBD3" },
  "04-one-by-one": { en: "Keep it or bin it.<br>He won’t mind.", da: "Gem eller kassér.<br>Han tager det pænt.", ground: "#FFB3CB" },
  "05-working": { en: "On your own phone.<br>It’s only charging.", da: "Alt på telefonen.<br>Den lader jo alligevel.", ground: "#FFF6EA",
    ipad: { en: "All on your iPad.<br>It’s only charging.", da: "Alt på din iPad.<br>Den lader jo alligevel." },
    mac: { en: "All on your Mac.<br>It’s plugged in.", da: "Alt på din Mac.<br>Den er jo på strøm." } },
  "06-saved": { en: "The original?<br>He leaves it alone.", da: "Originalen?<br>Den rører han ikke.", ground: "#2F5BEA", text: "#fff" },
};
const NAMES = Object.keys(SCREENS);

const [raw, out] = process.argv.slice(2);
if (!out) throw new Error("Usage: frame.mjs raw framed");
const site = new URL("../../site/static/", import.meta.url);
const data = (file, type) => `data:${type};base64,${readFileSync(file).toString("base64")}`;
const font = data(new URL("fonts/bagel-fat-one.woff2", site), "font/woff2");

// One strip of film runs through the whole row, so each picture carries on where the last one stopped.
const film = (at, W, H, isWide) => {
  // Below the caption when that is beside the screen.
  const y = (x) => H * (isWide ? 0.84 : 0.62) + Math.sin(((x + at * W) / W) * Math.PI * 0.8) * H * (isWide ? 0.05 : 0.1);
  const step = W / 60;
  let line = "";
  for (let x = -step * 8; x <= W + step * 8; x += step) line += `${line ? "L" : "M"}${x} ${y(x)}`;
  const wide = W * (isWide ? 0.12 : 0.27);
  // The holes start where the last picture's ended.
  const count = isWide ? 40 : 20;
  const holes = (side) => {
    const gap = W / count;
    let boxes = "";
    for (let i = -1; i <= count; i++) {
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
  const { ground, text = INK, [language]: caption } = screen;
  const at = NAMES.indexOf(screen.name);
  const u = W / 100;
  const wide = `
    body { flex-direction: row }
    h1 { width: ${55 * u}px; height: auto; font-size: ${5 * u}px; padding: 0 0 ${10 * u}px ${4 * u}px; justify-content: center }
    .stage { height: 100%; padding: ${5 * u}px 0; display: flex; justify-content: center }
    .phone { border-width: ${0.35 * u}px; border-radius: ${(corner * 36 + 0.35) * u}px; box-shadow: ${0.6 * u}px ${0.8 * u}px 0 rgb(35 18 27 / .28) }`;
  // Nearly as wide as the picture itself, so the caption gets less of the height.
  const tablet = `
    h1 { font-size: ${7 * u}px; height: ${23 * u}px; padding-top: ${4 * u}px }
    .phone { border-width: ${1.1 * u}px; border-radius: ${(corner * 74 + 1.1) * u}px }`;
  return `<!doctype html><html lang="${language}"><style>
    @font-face { font-family: Loud; src: url(${font}) }
    * { margin: 0; box-sizing: border-box }
    body { width: ${W}px; height: ${H}px; overflow: hidden; background: ${ground}; position: relative; display: flex; flex-direction: column; align-items: center }
    .film { position: absolute; inset: 0 }
    h1 { position: relative; font: 400 ${9 * u}px/1.08 Loud; color: ${text}; text-align: center; text-wrap: balance; padding: ${6.5 * u}px ${6 * u}px 0; height: ${31 * u}px; display: flex; align-items: center }
    .stage { position: relative; flex: 1; min-height: 0; padding: ${3 * u}px 0 ${7 * u}px }
    .phone { height: 100%; rotate: ${at % 2 ? 1.6 : -1.6}deg; border: ${1.5 * u}px solid ${INK}; border-radius: ${(corner * 64 + 1.5) * u}px; background: ${INK}; box-shadow: ${1.4 * u}px ${1.8 * u}px 0 rgb(35 18 27 / .28); overflow: hidden }
    .phone img { display: block; height: 100% }
    .phone { position: relative }
    /* The simulator's pictures only have it now and then. */
    .island { position: absolute; top: 1.46%; left: 50%; width: 28.4%; aspect-ratio: 375 / 110; translate: -50%; border-radius: 99px; background: #000 }
    ${device.isWide ? wide : device.isTablet ? tablet : ""}
  </style>${film(at, W, H, device.isWide)}<h1><span>${caption}</span></h1>
  <div class="stage"><div class="phone"><img src="${picture}">${device.hasIsland ? '<div class="island"></div>' : ""}</div></div></html>`;
};

mkdirSync(out, { recursive: true });
const browser = await chromium.launch();
for (const name of readdirSync(raw)) if (!DEVICES[name]) throw new Error(`${name} has no size yet. Add it to DEVICES.`);
for (const [name, device] of Object.entries(DEVICES)) {
  const source = join(raw, device.raw ?? name);
  if (!existsSync(source)) continue;
  const tab = await browser.newPage({ viewport: { width: device.width, height: device.height } });
  for (const language of ["en", "da"]) {
    const folder = join(source, language);
    const files = readdirSync(folder).filter((file) => file.endsWith(".png")).map((file) => file.slice(0, -4));
    // A screen without a caption, or a caption without its screen, would leave a hole in the store.
    const odd = [...files.filter((file) => !SCREENS[file]), ...NAMES.filter((screen) => !files.includes(screen))];
    if (odd.length) throw new Error(`${folder}: these don't match SCREENS: ${odd.join(", ")}`);
    for (const file of files) {
      await tab.setContent(page({ ...SCREENS[file], ...SCREENS[file][name], name: file }, device, language, data(join(folder, `${file}.png`), "image/png")));
      await tab.evaluate(async () => { await document.fonts.ready; await Promise.all([...document.images].map((image) => image.decode())); });
      const path = join(out, `${name}-${language}-${file}.png`);
      await tab.screenshot({ path });
      console.log(path);
    }
  }
  await tab.close();
}
await browser.close();
