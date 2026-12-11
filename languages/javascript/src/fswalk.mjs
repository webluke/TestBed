// Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//
// Approach: node:fs readdirSync(dir, { withFileTypes: true }) lists a folder together with each
// entry's type (from the directory listing itself, so symbolic links are reported as links and
// never followed). File sizes come from one lstatSync per file. Recursion uses an explicit
// stack of [path, relative path, depth]. The synchronous API is the plain choice for a
// single-threaded walk; the same calls work unchanged in Node.js, Deno and Bun.
//
// JavaScript notes: file names arrive as UTF-16 strings (decoded from the OS's wide/UTF-8 names),
// so non-ASCII names need no special handling; "non-ASCII" is a regex test for any code unit
// above U+007F. Forward slashes work as path separators on Windows too.

import { lstatSync, readdirSync } from "node:fs";
import process from "node:process";

const NON_ASCII = /[^\x00-\x7f]/;

function extension(name) {
  const dot = name.lastIndexOf(".");
  if (dot <= 0 || dot === name.length - 1) return "(none)";
  return name.slice(dot + 1).toLowerCase();
}

const root = process.argv[2];
let dirs = 0, files = 0, bytes = 0, emptyDirs = 0, nonAscii = 0, maxDepth = 0;
let largestPath = "", largestSize = -1;
const byExt = new Map(); // extension -> { files, bytes }

const stack = [[root, "", 0]];
while (stack.length > 0) {
  const [path, rel, depth] = stack.pop();
  const entries = readdirSync(path, { withFileTypes: true });
  if (entries.length === 0 && rel !== "") emptyDirs++;
  const d = depth + 1;
  if (entries.length > 0 && d > maxDepth) maxDepth = d;
  for (const entry of entries) {
    const name = entry.name;
    const full = `${path}/${name}`;
    const childRel = rel === "" ? name : `${rel}/${name}`;
    if (NON_ASCII.test(name)) nonAscii++;
    if (entry.isDirectory()) {
      dirs++;
      stack.push([full, childRel, d]);
    } else {
      files++;
      const size = lstatSync(full).size;
      bytes += size;
      const ext = extension(name);
      let agg = byExt.get(ext);
      if (agg === undefined) byExt.set(ext, (agg = { files: 0, bytes: 0 }));
      agg.files++;
      agg.bytes += size;
      if (size > largestSize) {
        largestSize = size;
        largestPath = childRel;
      }
    }
  }
}

const out = [
  `dirs=${dirs}`, `files=${files}`, `bytes=${bytes}`, `empty_dirs=${emptyDirs}`,
  `non_ascii=${nonAscii}`, `max_depth=${maxDepth}`, `largest=${largestPath} ${largestSize}`,
];
const exts = [...byExt].sort((x, y) => y[1].bytes - x[1].bytes || (x[0] < y[0] ? -1 : x[0] > y[0] ? 1 : 0));
for (const [ext, agg] of exts.slice(0, 10)) out.push(`ext=${ext} ${agg.files} ${agg.bytes}`);
console.log(out.join("\n"));
