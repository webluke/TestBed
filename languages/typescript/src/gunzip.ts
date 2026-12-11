// Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//
// Approach: node:zlib gunzipSync decompresses the whole member in memory and itself verifies the
// gzip trailer (CRC-32 and size mod 2^32), throwing on a mismatch. zlib does not expose the
// header fields, so the header is parsed here as well to get the original file name (FNAME),
// skipping FEXTRA/FCOMMENT/FHCRC when present. The CRC that is printed is read from the
// trailer, the last 8 bytes of a single-member file. Newlines are counted with a plain loop.
//
// TypeScript notes: node:zlib is the compression module of Node.js; Deno and Bun provide the same
// module (Bun over zlib, Deno over its Rust zlib bindings), and all three check the trailer.
// The FNAME field is ISO 8859-1 by definition, hence the latin1 decoding.

import { readFileSync } from "node:fs";
import { gunzipSync } from "node:zlib";
import type { Buffer } from "node:buffer";
import process from "node:process";

const FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16;

/** Returns the original file name stored in a gzip header ("" when FNAME is not set). */
function parseHeader(data: Buffer): string {
  if (data[0] !== 0x1f || data[1] !== 0x8b || data[2] !== 8) throw new Error("not a gzip/deflate file");
  const flags = data[3];
  let pos = 10;
  if (flags & FEXTRA) pos += 2 + data.readUInt16LE(pos);
  let name = "";
  if (flags & FNAME) {
    const end = data.indexOf(0, pos);
    name = data.toString("latin1", pos, end);
    pos = end + 1;
  }
  if (flags & FCOMMENT) pos = data.indexOf(0, pos) + 1;
  if (flags & FHCRC) pos += 2;
  return name;
}

const data: Buffer = readFileSync(process.argv[2]);
const name = parseHeader(data);
const out: Buffer = gunzipSync(data); // throws if the CRC-32 or the size in the trailer is wrong
const crc = data.readUInt32LE(data.length - 8);

let lines = 0;
for (let i = 0; i < out.length; i++) if (out[i] === 10) lines++;

console.log(`name=${name}\nbytes=${out.length}\nlines=${lines}\ncrc32=${crc.toString(16).padStart(8, "0")}`);
