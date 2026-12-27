// SPDX-License-Identifier: GPL-3.0-only

// Writes the licenses.json of the EasyRPG core. The licenses screen of
// the app reads it.
//
// Usage: node licenses.mjs <src folder> <vcpkg share folder> <output>
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const [src, share, output] = process.argv.slice(2);
const read = (path) => readFileSync(join(src, path), "utf8");

const entries = [
  { name: "EasyRPG Player", license: "GPL-3.0-or-later", text: read("player/COPYING") },
  { name: "liblcf", license: "MIT", text: read("player/lib/liblcf/COPYING") },
  {
    name: "EasyRPG RTP",
    license: "CC-BY-4.0",
    text: `${read("rtp/AUTHORS.md")}\n\n${read("rtp/COPYING")}`,
  },
];
// The notices of the code and the fonts inside EasyRPG Player.
const authors = ["player/docs/AUTHORS.md", "player/README.md"].filter((path) => existsSync(join(src, path)));
entries.push({ name: "EasyRPG Player components", license: "See the text", text: authors.map(read).join("\n\n") });

for (const port of readdirSync(share).sort()) {
  const file = join(share, port, "copyright");
  // The vcpkg-* ports are build tools.
  if (port.startsWith("vcpkg") || !existsSync(file)) continue;
  entries.push({ name: port, license: "See the text", text: readFileSync(file, "utf8") });
}
if (entries.length < 15) throw new Error(`only ${entries.length} notices`);
writeFileSync(output, JSON.stringify(entries, null, 1));
