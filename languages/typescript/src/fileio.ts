// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// Approach: synchronous fs calls (openSync/readSync/writeSync) on one reusable 64 KiB buffer,
// which is the straightforward way to stream a file when no concurrency is needed. The CRC
// table is built by hand as the spec requires (no zlib.crc32).
//
// TypeScript notes: bitwise operators work on 32-bit signed integers, so the CRC lives in an
// Int32Array table and an int32 variable; `>>>` is the unsigned (logical) shift, and the final
// `>>> 0` reinterprets the bits as an unsigned number for printing.

import { closeSync, openSync, readSync, writeSync } from "node:fs";
import process from "node:process";

const CHUNK = 65536;

function makeTable(): Int32Array {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c;
  }
  return table;
}

/** Feeds bytes[0..length) into a running (pre-inverted) CRC and returns the new value. */
function updateCrc(table: Int32Array, crc: number, bytes: Uint8Array, length: number): number {
  for (let i = 0; i < length; i++) crc = table[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  return crc;
}

const table = makeTable();
const input: number = openSync(process.argv[2], "r");
const output: number = openSync(process.argv[3], "w");
const buf = new Uint8Array(CHUNK);

let crc = 0xffffffff | 0;
let total = 0;
for (;;) {
  const got: number = readSync(input, buf, 0, CHUNK, null);
  if (got === 0) break;
  crc = updateCrc(table, crc, buf, got);
  // writeSync may in principle write fewer bytes than asked; loop until the chunk is out.
  for (let off = 0; off < got; ) off += writeSync(output, buf, off, got - off);
  total += got;
}
closeSync(input);
closeSync(output);

const hex: string = ((crc ^ 0xffffffff) >>> 0).toString(16).padStart(8, "0");
console.log(`bytes=${total}\ncrc32=${hex}`);
