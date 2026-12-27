// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

// Draws the app icon for iOS, the Mac, Android and the website from one drawing of
// Dodge. Needs Playwright with Chromium.
//
//   node design/icon/make-icons.mjs
import { createRequire } from "node:module";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { fileURLToPath } from "node:url";
const { chromium } = createRequire(import.meta.url)("playwright");

const root = fileURLToPath(new URL("../../", import.meta.url));
const save = (path, data) => {
  mkdirSync(dirname(root + path), { recursive: true });
  writeFileSync(root + path, data);
};

// Everything is a path, because Android's vector drawables have nothing else.
const rect = (x, y, w, h, r = 0) => r
  ? `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z`
  : `M${x} ${y}h${w}v${h}h${-w}Z`;
const circle = (x, y, r) => `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;
const lid = (x, r = 20) => `M${x - r} 96A${r} ${r} 0 0 1 ${x + r} 96Z`;

// Dodge from the UI sketches, cut off below the apron. The film and the body
// run past the edges of the icon, so that Android can move the layers.
const holes = (...xs) => xs.flatMap((x) => [rect(x, 77, 6, 6, 1.5), rect(x, 105, 6, 6, 1.5)]).join("");
const dodge = (c) => [
  { d: "M60 72H6l8 11-8 11 8 11-8 11H60Z", fill: c.film, stroke: c.line, width: 5 },
  { d: holes(22, 34, 46), fill: c.body },
  { d: rect(102, 14, 36, 26, 6), fill: c.cap },
  { d: rect(57, 50, 126, 200), fill: c.body },
  { d: rect(158, 53, 25, 197), fill: c.bodyShade },
  { d: rect(57, 150, 126, 100), fill: c.apron },
  { d: rect(158, 150, 25, 100), fill: c.apronShade },
  { d: "M57 150H183", stroke: c.line, width: 5 },
  { d: rect(57, 50, 126, 200), stroke: c.line, width: 5 },
  { d: "M98 172h44v18q0 8-8 8h-28q-8 0-8-8Z", fill: c.pocket, stroke: c.line, width: 4 },
  { d: "M124 178l5-22M133 178l3-22", stroke: c.tongs, width: 4 },
  { d: rect(46, 34, 148, 26, 11), fill: c.cap },
  { d: rect(58, 40, 60, 5, 2.5), fill: c.shine },
  { d: circle(97, 98, 20) + circle(143, 98, 20), fill: c.eyes, stroke: c.line, width: 5 },
  { d: circle(97, 103, 7.5) + circle(143, 103, 7.5), fill: c.pupils },
  { d: lid(97) + lid(143), fill: c.lids, stroke: c.line, width: 5 },
  { d: "M108 132H132", stroke: c.line, width: 5 },
];

const normal = {
  back: "#FF5A43", line: "#23121B", cap: "#23121B", shine: "#6B4456", film: "#6B3147",
  body: "#FFF6EA", bodyShade: "#F1D9CB", apron: "#2F5BEA", apronShade: "#2347BE",
  pocket: "#5C83FF", tongs: "#FFC629", eyes: "#FFFFFF", pupils: "#23121B", lids: "#FF8D78",
};
// Lit by the darkroom lamp. No background: iOS puts its own dark one behind.
const dark = {
  back: "none", line: "#1C0609", cap: "#9C1B20", shine: "#E0575A", film: "#7A1518",
  body: "#F0383B", bodyShade: "#CC2529", apron: "#8E1A2B", apronShade: "#761323",
  pocket: "#B0283A", tongs: "#FF8D78", eyes: "#FFB4A6", pupils: "#1C0609", lids: "#F0383B",
};
// iOS colours this one itself, so only light and dark count.
const tinted = {
  back: "#000000", line: "#000000", cap: "#8C8C8C", shine: "#D0D0D0", film: "#5A5A5A",
  body: "#F2F2F2", bodyShade: "#CFCFCF", apron: "#7A7A7A", apronShade: "#626262",
  pocket: "#A6A6A6", tongs: "#FFFFFF", eyes: "#FFFFFF", pupils: "#000000", lids: "#A6A6A6",
};

// One colour: what was a line is a gap here.
const eye = (x) => circle(x, 98, 22.5);
const oneColour = [
  { d: rect(102, 14, 36, 26, 6) + rect(46, 34, 148, 24, 11) },
  { d: rect(57, 63, 126, 84) + eye(97) + eye(143) + rect(107, 129.5, 26, 5, 2.5), evenOdd: true },
  { d: rect(57, 152, 126, 98) + "M98 172h44v18q0 8-8 8h-28q-8 0-8-8Z", evenOdd: true },
  { d: lid(97, 17.5) + lid(143, 17.5) + circle(97, 103, 7.5) + circle(143, 103, 7.5) },
  { d: "M52 72H6l8 11-8 11 8 11-8 11H52Z" + holes(18, 29, 40), evenOdd: true },
];

// Where the drawing sits on a 1024 point icon.
const scale = 5, x = -88, y = 104;

const svgPaths = (paths) => paths.map((p) =>
  `<path d="${p.d}" fill="${p.fill ?? "none"}"${p.stroke ? ` stroke="${p.stroke}" stroke-width="${p.width}"` : ""}/>`).join("\n");
const svg = (c, radius) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><clipPath id="edge"><path d="${rect(0, 0, 1024, 1024, radius)}"/></clipPath></defs>
<g clip-path="url(#edge)"><rect width="1024" height="1024" fill="${c.back}"/>
<g transform="translate(${x} ${y}) scale(${scale})" stroke-linejoin="round" stroke-linecap="round">
${svgPaths(dodge(c))}
</g></g></svg>
`;

// An Android icon is 108 dp, of which the middle 72 are normally seen.
const unit = 72 / 1024;
const round = (n) => +n.toFixed(4);
const vector = (paths) => `<?xml version="1.0" encoding="utf-8"?>
<!-- Made by design/icon/make-icons.mjs. Change it there. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <group
        android:scaleX="${round(scale * unit)}"
        android:scaleY="${round(scale * unit)}"
        android:translateX="${round(18 + x * unit)}"
        android:translateY="${round(18 + y * unit)}">
${paths.map((p) => `        <path${[
    p.fill && ["fillColor", p.fill],
    p.evenOdd && ["fillType", "evenOdd"],
    p.stroke && ["strokeColor", p.stroke],
    p.stroke && ["strokeWidth", p.width],
    p.stroke && ["strokeLineCap", "round"],
    p.stroke && ["strokeLineJoin", "round"],
    ["pathData", p.d],
  ].filter(Boolean).map(([k, v]) => `\n            android:${k}="${v}"`).join("")} />`).join("\n")}
    </group>
</vector>
`;

const ios = "LateDeveloper/Assets.xcassets/AppIcon.appiconset/";
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
for (const [name, colours] of Object.entries({ icon: normal, "icon-dark": dark, "icon-tinted": tinted })) {
  await page.setContent(`<style>body{margin:0}svg{display:block}</style>${svg(colours, 0)}`);
  save(`${ios}${name}.png`, await page.screenshot({ omitBackground: colours === dark }));
}

// The Mac's icons bring their own rounded shape, with air around it. The picture is 824 of the 1024 points.
const mac = [];
for (const [size, factors] of [[16, [1, 2]], [32, [1, 2]], [128, [1, 2]], [256, [1, 2]], [512, [1, 2]]]) {
  for (const factor of factors) {
    const pixels = size * factor, filename = `mac-${pixels}.png`;
    mac.push({ filename, idiom: "mac", scale: `${factor}x`, size: `${size}x${size}` });
    await page.setViewportSize({ width: pixels, height: pixels });
    await page.setContent(`<style>body{margin:0}svg{display:block;position:absolute;left:${pixels * 100 / 1024}px;top:${pixels * 100 / 1024}px;width:${pixels * 824 / 1024}px;height:${pixels * 824 / 1024}px}</style>${svg(normal, 230)}`);
    save(`${ios}${filename}`, await page.screenshot({ omitBackground: true }));
  }
}
await browser.close();
const contents = JSON.parse(readFileSync(`${root}${ios}Contents.json`));
contents.images = [...contents.images.filter((image) => image.idiom !== "mac"), ...mac];
save(`${ios}Contents.json`, JSON.stringify(contents, null, 2).replaceAll('": ', '" : ') + "\n");

// Dodge's head for the Mac's menu bar, which colours it itself.
const head = [oneColour[0], oneColour[1], oneColour[3]];
save("LateDeveloper/Assets.xcassets/menuBar.imageset/menuBar.svg", `<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="44 6 152 152">
${head.map((p) => `<path d="${p.d}" fill="#000000"${p.evenOdd ? ' fill-rule="evenodd"' : ""}/>`).join("\n")}
</svg>
`);

const res = "android/app/src/main/res/drawable/";
save(`${res}ic_launcher_foreground.xml`, vector(dodge(normal)));
save(`${res}ic_launcher_monochrome.xml`, vector(oneColour.map((p) => ({ ...p, fill: "#000000" }))));
save("site/static/img/icon.svg", svg(normal, 225));
