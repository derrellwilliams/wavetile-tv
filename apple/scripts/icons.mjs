// Copies the Phosphor icons named in Glyph.swift into the app's asset catalog as 24pt template
// vectors, from the @phosphor-icons/core package this repo already pins (no download).
// Run from the repo root: node apple/scripts/icons.mjs
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const at = (path) => fileURLToPath(new URL(path, import.meta.url));
const design = "../Packages/WavetileTVKit/Sources/DesignSystem/";
const swift = readFileSync(at(`${design}Glyph.swift`), "utf8");
const list = swift.slice(swift.indexOf("public enum Glyph"), swift.indexOf("/// 24pt template image"));
const names = [...list.matchAll(/case `?(\w+)`?(?: = "([a-z-]+)")?/g)].map((match) => match[2] ?? match[1]);

const catalog = at(`${design}Resources/Icons.xcassets`);
const json = (value) => `${JSON.stringify(value, null, 2)}\n`;
const info = { author: "xcode", version: 1 };
rmSync(catalog, { recursive: true, force: true });
mkdirSync(catalog, { recursive: true });
writeFileSync(`${catalog}/Contents.json`, json({ info }));

for (const name of names) {
  const weight = name.endsWith("-fill") ? "fill" : "bold";
  const file = weight === "fill" ? name : `${name}-bold`;
  const svg = readFileSync(at(`../../node_modules/@phosphor-icons/core/assets/${weight}/${file}.svg`), "utf8")
    .replace("<svg ", '<svg width="24" height="24" ')
    .replaceAll("currentColor", "#000000");
  const dir = `${catalog}/${name}.imageset`;
  mkdirSync(dir);
  writeFileSync(`${dir}/${name}.svg`, svg);
  writeFileSync(
    `${dir}/Contents.json`,
    json({
      images: [{ filename: `${name}.svg`, idiom: "universal" }],
      info,
      properties: { "preserves-vector-representation": true, "template-rendering-intent": "template" },
    }),
  );
}
console.log(`wrote ${names.length} icons`);
