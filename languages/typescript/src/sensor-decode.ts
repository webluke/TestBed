// Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
//
// Approach: the file is read in 64 KiB chunks (readSync) into a small rolling buffer: before
// each step the decoder makes sure at least one whole packet (13 bytes) of look-ahead is
// buffered, moving the unread tail to the front and appending the next chunk (bounded memory).
// It follows the spec's scan rule exactly: a 0xA5 byte starts a candidate packet that is either
// valid (taken whole) or rejected (truncated, bad header or bad CRC: skip one byte).
// Uint8Array.indexOf jumps over runs without a sync byte. The CRC-16/CCITT-FALSE is
// hand-written and table-driven (Uint16Array); payload fields are read with a DataView
// (little-endian).
//
// TypeScript notes: sums stay below 2^53 as the spec promises, so `number` is exact. The
// rounded mean computes 2 * |sum| + count, which can pass 2^53 for the GPS sums, so that one
// division per field is done in bigint.

import { closeSync, openSync, readSync } from "node:fs";
import process from "node:process";

const CHUNK = 64 * 1024;
const SYNC = 0xa5;
const PAYLOAD_LEN = [0, 2, 6, 8, 2]; // by type 1..4
const MAX_PACKET = 3 + 8 + 2;

const TABLE = new Uint16Array(256);
for (let n = 0; n < 256; n++) {
  let c = n << 8;
  for (let k = 0; k < 8; k++) c = c & 0x8000 ? (c << 1) ^ 0x1021 : c << 1;
  TABLE[n] = c & 0xffff;
}

function crc16(data: Uint8Array, start: number, end: number): number {
  let crc = 0xffff;
  for (let i = start; i < end; i++) crc = ((crc << 8) & 0xffff) ^ TABLE[(crc >> 8) ^ data[i]];
  return crc;
}

/** min, max and exact sum of one integer field. */
class Stat {
  lo = Infinity;
  hi = -Infinity;
  total = 0;
  add(v: number): void {
    if (v < this.lo) this.lo = v;
    if (v > this.hi) this.hi = v;
    this.total += v;
  }
  /** sum / count rounded half away from zero. */
  mean(count: number): number {
    const s = BigInt(this.total), c = BigInt(count);
    const q = (2n * (s < 0n ? -s : s) + c) / (2n * c);
    return Number(s < 0n ? -q : q);
  }
}

/** An integer in units of 10^-decimals as a decimal string: -5, 2 -> "-0.05". */
function fixed(v: number, decimals: number): string {
  const s = String(Math.abs(v)).padStart(decimals + 1, "0");
  return `${v < 0 ? "-" : ""}${s.slice(0, -decimals)}.${s.slice(-decimals)}`;
}

const counts = [0, 0, 0, 0, 0];
const temp = new Stat(), battery = new Stat();
const accel = [new Stat(), new Stat(), new Stat()];
const gps = [new Stat(), new Stat()];
let totalBytes = 0, badHeader = 0, badCrc = 0, truncated = 0, gaps = 0, skipped = 0;
let inGap = false;

const buf = new Uint8Array(CHUNK + MAX_PACKET);
const view = new DataView(buf.buffer);
let len = 0; // bytes in buf
let pos = 0; // index into buf
let eof = false;
const fd = openSync(process.argv[2], "r");

function skip(count: number): void {
  if (!inGap) {
    gaps++;
    inGap = true;
  }
  skipped += count;
}

for (;;) {
  // Keep at least one whole packet of look-ahead unless the file has ended.
  if (!eof && len - pos < MAX_PACKET) {
    buf.copyWithin(0, pos, len);
    len -= pos;
    pos = 0;
    const got = readSync(fd, buf, len, CHUNK, null);
    if (got > 0) {
      totalBytes += got;
      len += got;
      continue;
    }
    eof = true;
  }
  if (pos >= len) break;
  if (buf[pos] !== SYNC) {
    let next = buf.indexOf(SYNC, pos);
    if (next < 0 || next > len) next = len;
    skip(next - pos);
    pos = next;
    continue;
  }
  // Candidate packet at pos.
  const avail = len - pos;
  let ok = false;
  let type = 0, plen = 0;
  if (avail < 3) {
    truncated++;
  } else {
    type = buf[pos + 1];
    plen = buf[pos + 2];
    if (type < 1 || type > 4 || PAYLOAD_LEN[type] !== plen) badHeader++;
    else if (avail < 3 + plen + 2) truncated++;
    else if (crc16(buf, pos + 1, pos + 3 + plen) !== ((buf[pos + 3 + plen] << 8) | buf[pos + 4 + plen])) badCrc++;
    else ok = true;
  }
  if (!ok) {
    skip(1);
    pos++;
    continue;
  }
  const p = pos + 3;
  counts[type]++;
  if (type === 1) {
    temp.add(view.getInt16(p, true));
  } else if (type === 2) {
    accel[0].add(view.getInt16(p, true));
    accel[1].add(view.getInt16(p + 2, true));
    accel[2].add(view.getInt16(p + 4, true));
  } else if (type === 3) {
    gps[0].add(view.getInt32(p, true));
    gps[1].add(view.getInt32(p + 4, true));
  } else {
    battery.add(view.getUint16(p, true));
  }
  pos += 3 + plen + 2;
  inGap = false;
}
closeSync(fd);

const triple = (s: Stat, n: number, conv: (v: number) => string): string => `${conv(s.lo)}/${conv(s.hi)}/${conv(s.mean(n))}`;
const out = [`bytes=${totalBytes}`, `packets=${counts[1] + counts[2] + counts[3] + counts[4]}`];
let n = counts[1];
out.push(`temperature count=${n}` + (n ? ` min=${fixed(temp.lo, 2)} max=${fixed(temp.hi, 2)} mean=${fixed(temp.mean(n), 2)}` : ""));
n = counts[2];
out.push(`accel count=${n}` + (n ? " " + ["x", "y", "z"].map((axis, i) => `${axis}=${triple(accel[i], n, String)}`).join(" ") : ""));
n = counts[3];
out.push(`gps count=${n}` + (n ? " " + ["lat", "lon"].map((name, i) => `${name}=${triple(gps[i], n, (v) => fixed(v, 7))}`).join(" ") : ""));
n = counts[4];
out.push(`battery count=${n}` + (n ? ` min=${battery.lo} max=${battery.hi} mean=${battery.mean(n)}` : ""));
out.push(`bad_header=${badHeader}`, `bad_crc=${badCrc}`, `truncated=${truncated}`, `gaps=${gaps}`, `skipped_bytes=${skipped}`);
console.log(out.join("\n"));
