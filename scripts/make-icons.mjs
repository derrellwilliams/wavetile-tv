// Draws every launcher icon: the cube from Wavetile (WavetileMark.swift), in tan on the near-black
// canvas, at its resting pose (edges to the top middle, right middle and bottom-left corner).
// Run: npm run icons
//   webos/icon.png 80×80 and webos/largeIcon.png 130×130
//   apple AppIcon.appiconset: AppIcon.png, AppIcon-Dark.png (clear background), AppIcon-Tinted.png (gray)
//   apple ApptvOS brand assets: layered app icon (400×240, 1280×768) and Top Shelf banners
//   android mipmap-*/ic_launcher.png (square), ic_launcher_round.png, ic_launcher_foreground.png (adaptive layer)
import { deflateSync, crc32 } from "node:zlib";
import { mkdirSync, writeFileSync } from "node:fs";

const INK = [0x1a, 0x1a, 0x1a];
const TAN = [0xec, 0xe4, 0xd2];

function chunk(type, data) {
  const body = Buffer.concat([Buffer.from(type, "ascii"), data]);
  const out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc32(body) >>> 0, body.length + 4);
  return out;
}

// The mark on Wavetile's 100-unit grid (WavetileMark.draw): a rounded frame 10 to 90 with radius 8,
// three butt-capped edges from the center (50, 50), and a hub dot as wide as the line.
const FRAME_HALF = 40;
const FRAME_RADIUS = 8;
const CENTER = 50;
const ENDS = [
  [50, 12], // top middle
  [88, 50], // right middle
  [12, 88], // bottom-left corner
];
// At 1024 px the first two would stop visibly short of the frame, so they run into it.
const LARGE_ENDS = [[50, 10], [90, 50], [12, 88]];

// Same weight as the app: Wavetile draws the line at 2.25 pt however big the mark is, which on its
// 96 pt splash is 2.34 grid units. The mark's box is 75% of the icon, so the line is 1.76% of the
// icon, the weight the old wave icon had.
const BOX = 0.75;
const LINE = 2.25 / 0.96; // grid units

// Signed distance (negative inside) from a point to the cube's ink, in grid units.
function sd(px, py, ends) {
  const half = LINE / 2;
  // Frame: the outline of a rounded square, stroked on its path.
  const qx = Math.abs(px - CENTER) - (FRAME_HALF - FRAME_RADIUS);
  const qy = Math.abs(py - CENTER) - (FRAME_HALF - FRAME_RADIUS);
  const box = Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - FRAME_RADIUS;
  let best = Math.abs(box) - half;
  // Hub dot.
  best = Math.min(best, Math.hypot(px - CENTER, py - CENTER) - half);
  // Edges: rectangles with square ends.
  for (const [ex, ey] of ends) {
    const dx = ex - CENTER;
    const dy = ey - CENTER;
    const len = Math.hypot(dx, dy);
    const ux = dx / len;
    const uy = dy / len;
    const rx = px - (CENTER + dx / 2);
    const ry = py - (CENTER + dy / 2);
    const along = Math.abs(rx * ux + ry * uy) - len / 2;
    const across = Math.abs(-rx * uy + ry * ux) - half;
    const d = Math.hypot(Math.max(along, 0), Math.max(across, 0)) + Math.min(Math.max(along, across), 0);
    best = Math.min(best, d);
  }
  return best;
}

/**
 * PNG, RGBA unless `opaque` (the App Store refuses an app icon with an alpha channel). `shape` is "square" (ink fills the canvas), "round" (ink in a circle, clear outside) or
 * "layer" (cube only, clear background, for an adaptive icon: the visible window is 72 of 108 dp), or
 * "clear" (cube only, clear background, at the full size).
 */
function png(size, shape = "square", { opaque = false, back = INK, front = TAN, ends = ENDS } = {}) {
  const channels = opaque ? 3 : 4;
  const visible = shape === "layer" ? (size * 72) / 108 : size;
  const scale = (visible * BOX) / 100; // pixels per grid unit
  const origin = (size - 100 * scale) / 2;
  const rows = Buffer.alloc(size * (size * channels + 1));
  for (let y = 0; y < size; y++) {
    const row = y * (size * channels + 1);
    for (let x = 0; x < size; x++) {
      const gx = (x + 0.5 - origin) / scale;
      const gy = (y + 0.5 - origin) / scale;
      const cover = Math.max(0, Math.min(1, 0.5 - sd(gx, gy, ends) * scale));
      let alpha = 255;
      let ink = cover;
      if (shape === "round") {
        const r = size / 2;
        alpha = Math.round(255 * Math.max(0, Math.min(1, r - Math.hypot(x + 0.5 - r, y + 0.5 - r) + 0.5)));
      } else if (shape === "layer" || shape === "clear") {
        alpha = Math.round(255 * cover);
        ink = 1;
      }
      const at = row + 1 + x * channels;
      for (let c = 0; c < 3; c++) rows[at + c] = Math.round(back[c] + (front[c] - back[c]) * ink);
      if (!opaque) rows[at + 3] = alpha;
    }
  }
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size, 0);
  header.writeUInt32BE(size, 4);
  header.set([8, opaque ? 2 : 6, 0, 0, 0], 8); // 8-bit RGB or RGBA
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(rows)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

const webos = new URL("../webos/", import.meta.url);
writeFileSync(new URL("icon.png", webos), png(80));
writeFileSync(new URL("largeIcon.png", webos), png(130));

// iPhone: iOS puts its own dark background behind the dark icon and colors the gray one itself.
const apple = new URL("../apple/AppiOS/Assets.xcassets/AppIcon.appiconset/", import.meta.url);
writeFileSync(new URL("AppIcon.png", apple), png(1024, "square", { opaque: true, ends: LARGE_ENDS }));
writeFileSync(new URL("AppIcon-Dark.png", apple), png(1024, "clear", { ends: LARGE_ENDS }));
writeFileSync(new URL("AppIcon-Tinted.png", apple), png(1024, "square", { opaque: true, back: [0, 0, 0], front: [255, 255, 255], ends: LARGE_ENDS }));

// Android: launcher icon 48 dp, adaptive layer 108 dp, at each density.
const DENSITIES = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
for (const [name, k] of Object.entries(DENSITIES)) {
  const dir = new URL(`../android/app/src/main/res/mipmap-${name}/`, import.meta.url);
  writeFileSync(new URL("ic_launcher.png", dir), png(48 * k, "square"));
  writeFileSync(new URL("ic_launcher_round.png", dir), png(48 * k, "round"));
  writeFileSync(new URL("ic_launcher_foreground.png", dir), png(108 * k, "layer"));
}
// Apple TV: a layered icon (ink back, cube front, so tvOS can tilt them apart under focus) and
// the Top Shelf banners. All opaque except the front layer.
/** w×h PNG with the cube centered, its box `mark` × the height. `clear` leaves only the cube. */
function banner(w, h, { mark = 0.6, clear = false, cube = true } = {}) {
  const channels = clear ? 4 : 3;
  const scale = (h * mark) / 100;
  const ox = (w - 100 * scale) / 2;
  const oy = (h - 100 * scale) / 2;
  const rows = Buffer.alloc(h * (w * channels + 1));
  for (let y = 0; y < h; y++) {
    const row = y * (w * channels + 1);
    for (let x = 0; x < w; x++) {
      const cover = cube ? Math.max(0, Math.min(1, 0.5 - sd((x + 0.5 - ox) / scale, (y + 0.5 - oy) / scale, LARGE_ENDS) * scale)) : 0;
      const at = row + 1 + x * channels;
      for (let c = 0; c < 3; c++) rows[at + c] = clear ? TAN[c] : Math.round(INK[c] + (TAN[c] - INK[c]) * cover);
      if (clear) rows[at + 3] = Math.round(255 * cover);
    }
  }
  const header = Buffer.alloc(13);
  header.writeUInt32BE(w, 0);
  header.writeUInt32BE(h, 4);
  header.set([8, clear ? 6 : 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(rows)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

const tv = new URL("../apple/ApptvOS/Assets.xcassets/App Icon & Top Shelf Image.brandassets/", import.meta.url);
const json = (info) => JSON.stringify({ ...info, info: { author: "xcode", version: 1 } }, null, 2) + "\n";
function imageset(dir, name, sizes, draw) {
  const set = new URL(`${dir}/`, tv);
  mkdirSync(set, { recursive: true });
  const images = sizes.map(([w, h, scale]) => {
    const file = `${name}${scale > 1 ? `@${scale}x` : ""}.png`;
    writeFileSync(new URL(file, set), draw(w * scale, h * scale));
    return { filename: file, idiom: "tv", scale: `${scale}x` };
  });
  writeFileSync(new URL("Contents.json", set), json({ images }));
}
function stack(name, w, h, scales) {
  const sizes = scales.map((scale) => [w, h, scale]);
  imageset(`${name}.imagestack/Back.imagestacklayer/Content.imageset`, "Back", sizes, (pw, ph) => banner(pw, ph, { cube: false }));
  imageset(`${name}.imagestack/Front.imagestacklayer/Content.imageset`, "Front", sizes, (pw, ph) => banner(pw, ph, { clear: true }));
  for (const layer of ["Back", "Front"]) writeFileSync(new URL(`${name}.imagestack/${layer}.imagestacklayer/Contents.json`, tv), json({}));
  writeFileSync(new URL(`${name}.imagestack/Contents.json`, tv), json({ layers: [{ filename: "Front.imagestacklayer" }, { filename: "Back.imagestacklayer" }] }));
}
stack("App Icon", 400, 240, [1, 2]);
stack("App Icon - App Store", 1280, 768, [1]);
imageset("Top Shelf Image.imageset", "TopShelf", [[1920, 720, 1], [1920, 720, 2]], (w, h) => banner(w, h, { mark: 0.4 }));
imageset("Top Shelf Image Wide.imageset", "TopShelfWide", [[2320, 720, 1], [2320, 720, 2]], (w, h) => banner(w, h, { mark: 0.4 }));
writeFileSync(new URL("Contents.json", tv), json({
  assets: [
    { filename: "App Icon - App Store.imagestack", idiom: "tv", role: "primary-app-icon", size: "1280x768" },
    { filename: "App Icon.imagestack", idiom: "tv", role: "primary-app-icon", size: "400x240" },
    { filename: "Top Shelf Image Wide.imageset", idiom: "tv", role: "top-shelf-image-wide", size: "2320x720" },
    { filename: "Top Shelf Image.imageset", idiom: "tv", role: "top-shelf-image", size: "1920x720" },
  ],
}));
console.log("wrote webos, iPhone, Apple TV and android icons");
