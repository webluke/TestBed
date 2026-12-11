// Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
//
// Approach: each tree is walked with node:fs readdirSync(dir, { withFileTypes: true }) and an
// explicit stack; every regular file is hashed with node:crypto createHash("sha256") (the
// runtime's own SHA-256, backed by its crypto library), reading the whole file (each is under
// 1 MB). Paths are joined with "/" on every OS. The union of paths is sorted, each path gets a
// COPY, DELETE or SAME line, and COPY files are copied into the output folder with copyFileSync
// after mkdirSync(..., { recursive: true }) of their parent folder.
//
// TypeScript notes: the spec guarantees no characters above U+D7FF, so the default string sort
// (UTF-16 code units) equals UTF-8 byte order. Names are read and written back unchanged; Node,
// Deno and Bun use the wide-character file APIs on Windows.

import { createHash } from "node:crypto";
import { copyFileSync, mkdirSync, readdirSync, readFileSync, statSync } from "node:fs";
import process from "node:process";

/** Relative path ("/"-separated) -> SHA-256 hex of every regular file under root. */
function scan(root: string): Map<string, string> {
  const out = new Map<string, string>();
  const stack: string[] = [""];
  while (stack.length > 0) {
    const rel = stack.pop()!;
    for (const entry of readdirSync(rel === "" ? root : `${root}/${rel}`, { withFileTypes: true })) {
      const path = rel === "" ? entry.name : `${rel}/${entry.name}`;
      if (entry.isDirectory()) stack.push(path);
      else if (entry.isFile()) out.set(path, createHash("sha256").update(readFileSync(`${root}/${path}`)).digest("hex"));
    }
  }
  return out;
}

const [srcRoot, dstRoot, outRoot] = process.argv.slice(2, 5);
const src = scan(srcRoot);
const dst = scan(dstRoot);

let copy = 0, del = 0, same = 0, copiedBytes = 0;
const plan: string[] = [];
const madeDirs = new Set<string>();
for (const rel of [...new Set([...src.keys(), ...dst.keys()])].sort()) {
  const s = src.get(rel), d = dst.get(rel);
  if (s === undefined) {
    plan.push(`DELETE\t${rel}\t${d}`);
    del++;
  } else if (s === d) {
    plan.push(`SAME\t${rel}\t${s}`);
    same++;
  } else {
    plan.push(`COPY\t${rel}\t${s}`);
    copy++;
    const target = `${outRoot}/${rel}`;
    const dir = target.slice(0, target.lastIndexOf("/"));
    if (!madeDirs.has(dir)) {
      mkdirSync(dir, { recursive: true });
      madeDirs.add(dir);
    }
    copyFileSync(`${srcRoot}/${rel}`, target);
    copiedBytes += statSync(target).size;
  }
}
mkdirSync(outRoot, { recursive: true }); // exists even if nothing was copied

process.stdout.write([
  `src_files=${src.size}`,
  `dst_files=${dst.size}`,
  `copy=${copy}`,
  `delete=${del}`,
  `same=${same}`,
  `copied_bytes=${copiedBytes}`,
  ...plan,
].join("\n") + "\n");
