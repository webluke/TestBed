// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: images are flat typed arrays indexed y*w + x. The blur is separable: a horizontal
// 3-tap sum per row (with clamped edges), then a vertical 3-tap sum of those, then integer
// division by 9 - the same result as summing the 9 neighbours directly.
//
// TypeScript notes: `(x / k) | 0` is the usual integer (truncating) division for non-negative
// int32 values. readFileSync returns a Buffer (a Uint8Array subclass), so the pixels are read
// in place with subarray(). Sums stay far below 2^53, so plain numbers are exact.

import { readFileSync, writeFileSync } from "node:fs";
import process from "node:process";

interface RgbImage {
  width: number;
  height: number;
  rgb: Uint8Array; // width*height*3 bytes, row-major R,G,B
}

const isSpace = (b: number | undefined): boolean =>
  b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;

/** Parses a binary PPM: "P6" w h maxval, each separated by whitespace, then one whitespace byte. */
function readPpm(path: string): RgbImage {
  const data = readFileSync(path);
  const fields: string[] = [];
  let pos = 0;
  while (fields.length < 4) {
    while (isSpace(data[pos])) pos++;
    const start = pos;
    while (pos < data.length && !isSpace(data[pos])) pos++;
    fields.push(data.toString("latin1", start, pos));
  }
  pos++; // the single whitespace byte after maxval
  if (fields[0] !== "P6") throw new Error("not a binary PPM");
  const width = Number(fields[1]);
  const height = Number(fields[2]);
  return { width, height, rgb: data.subarray(pos, pos + width * height * 3) };
}

/** g = floor((299R + 587G + 114B) / 1000) per pixel. */
function grayscale({ width, height, rgb }: RgbImage): Uint8Array {
  const gray = new Uint8Array(width * height);
  for (let i = 0, p = 0; i < gray.length; i++, p += 3) {
    gray[i] = ((299 * rgb[p] + 587 * rgb[p + 1] + 114 * rgb[p + 2]) / 1000) | 0;
  }
  return gray;
}

/** 3x3 box blur with clamped edges, computed as two separable 3-tap passes. */
function boxBlur(gray: Uint8Array, w: number, h: number): Uint8Array {
  const hsum = new Uint16Array(w * h);
  for (let y = 0; y < h; y++) {
    const row = y * w;
    for (let x = 0; x < w; x++) {
      const left = x > 0 ? x - 1 : 0;
      const right = x < w - 1 ? x + 1 : w - 1;
      hsum[row + x] = gray[row + left] + gray[row + x] + gray[row + right];
    }
  }

  const out = new Uint8Array(w * h);
  for (let y = 0; y < h; y++) {
    const up = (y > 0 ? y - 1 : 0) * w;
    const mid = y * w;
    const down = (y < h - 1 ? y + 1 : h - 1) * w;
    for (let x = 0; x < w; x++) {
      out[mid + x] = ((hsum[up + x] + hsum[mid + x] + hsum[down + x]) / 9) | 0;
    }
  }
  return out;
}

function writePgm(path: string, w: number, h: number, pixels: Uint8Array): void {
  const header = new TextEncoder().encode(`P5\n${w} ${h}\n255\n`);
  const file = new Uint8Array(header.length + pixels.length);
  file.set(header);
  file.set(pixels, header.length);
  writeFileSync(path, file);
}

const image = readPpm(process.argv[2]);
const { width: w, height: h } = image;
const out = boxBlur(grayscale(image), w, h);
writePgm(process.argv[3], w, h, out);

let sum = 0;
let weighted = 0;
for (let i = 0; i < out.length; i++) {
  sum += out[i];
  weighted += out[i] * ((i % 251) + 1);
}

console.log(`width=${w}\nheight=${h}\nsum=${sum}\nweighted=${weighted}`);
