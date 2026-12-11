// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: images are flat typed arrays indexed y*w + x. The blur is separable: a horizontal
// 3-tap sum per row (with clamped edges), then a vertical 3-tap sum of those, then integer
// division by 9 - the same result as summing the 9 neighbours directly.
//
// JavaScript notes: `(x / k) | 0` is the usual integer (truncating) division for non-negative
// int32 values. readFileSync returns a Buffer, a Uint8Array subclass, so the pixel bytes are
// read in place without copying. Sums stay far below 2^53, so plain numbers are exact.

import { readFileSync, writeFileSync } from "node:fs";
import process from "node:process";

/** Parses a binary PPM: "P6" w h maxval, each separated by whitespace, then one whitespace byte. */
function readPpm(path) {
  const data = readFileSync(path);
  const isSpace = (b) => b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;
  const fields = [];
  let pos = 0;
  while (fields.length < 4) {
    while (isSpace(data[pos])) pos++;
    const start = pos;
    while (!isSpace(data[pos])) pos++;
    fields.push(data.toString("latin1", start, pos));
  }
  pos++; // the single whitespace byte after maxval
  if (fields[0] !== "P6") throw new Error("not a binary PPM");
  const w = Number(fields[1]);
  const h = Number(fields[2]);
  return { w, h, rgb: data.subarray(pos, pos + w * h * 3) };
}

const { w, h, rgb } = readPpm(process.argv[2]);
const size = w * h;

// grayscale: g = floor((299R + 587G + 114B) / 1000)
const gray = new Uint8Array(size);
for (let i = 0, p = 0; i < size; i++, p += 3) {
  gray[i] = ((299 * rgb[p] + 587 * rgb[p + 1] + 114 * rgb[p + 2]) / 1000) | 0;
}

// horizontal pass: sum of left, centre, right with x clamped to [0, w-1]
const hsum = new Uint16Array(size);
for (let y = 0; y < h; y++) {
  const row = y * w;
  for (let x = 0; x < w; x++) {
    const left = x > 0 ? x - 1 : 0;
    const right = x < w - 1 ? x + 1 : w - 1;
    hsum[row + x] = gray[row + left] + gray[row + x] + gray[row + right];
  }
}

// vertical pass: sum of rows above, here, below with y clamped, then /9
const out = new Uint8Array(size);
for (let y = 0; y < h; y++) {
  const up = (y > 0 ? y - 1 : 0) * w;
  const mid = y * w;
  const down = (y < h - 1 ? y + 1 : h - 1) * w;
  for (let x = 0; x < w; x++) {
    out[mid + x] = ((hsum[up + x] + hsum[mid + x] + hsum[down + x]) / 9) | 0;
  }
}

const header = new TextEncoder().encode(`P5\n${w} ${h}\n255\n`);
const file = new Uint8Array(header.length + size);
file.set(header);
file.set(out, header.length);
writeFileSync(process.argv[3], file);

let sum = 0;
let weighted = 0;
for (let i = 0; i < size; i++) {
  sum += out[i];
  weighted += out[i] * ((i % 251) + 1);
}

console.log(`width=${w}\nheight=${h}\nsum=${sum}\nweighted=${weighted}`);
