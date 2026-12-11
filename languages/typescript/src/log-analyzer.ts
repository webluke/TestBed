// Task: log-analyzer - web access log analysis (combined log format + response time).
//
// Approach: the log is streamed in 1 MiB chunks (readSync into one reused buffer); the bytes are
// ASCII, so each chunk is decoded as latin1 and split into lines, with the unfinished last line
// carried over to the next chunk. Every line is matched with the built-in RegExp engine against
// the spec's expression, anchored with ^...$ (without the m flag, $ matches only at the very
// end, and the line has no "\n" by then). Lines that don't match, or whose month name is
// unknown, are malformed. Per-URL response times are kept in arrays for the exact nearest-rank
// p95; everything else is counters in Maps.
//
// TypeScript notes: all counts and the byte sum stay below 2^53, so `number` is exact. URLs and
// hour keys are ASCII, so the default string order (UTF-16 code units) is byte order.

import { Buffer } from "node:buffer";
import { closeSync, openSync, readSync } from "node:fs";
import process from "node:process";

const LINE = new RegExp(
  "^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] " +
    '"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)" ([1-5]\\d\\d) (\\d+|-) "([^"]*)" "([^"]*)" (\\d+)$',
);
const MONTHS = new Map<string, string>(
  "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ").map((m, i): [string, string] => [m, String(i + 1).padStart(2, "0")]),
);
const MIN_P95_REQUESTS = 20;
const CHUNK = 1 << 20;

interface P95 { url: string; n: number; p: number }

/** count/total as a percentage with two decimals, rounded half-up in integer arithmetic. */
function pct(count: number, total: number): string {
  const h = total === 0 ? 0 : Math.floor((count * 20000 + total) / (2 * total));
  return `${Math.floor(h / 100)}.${String(h % 100).padStart(2, "0")}`;
}

let lines = 0, malformed = 0, totalBytes = 0;
const ips = new Set<string>();
const statusClass = [0, 0, 0, 0, 0, 0];
const hours = new Map<string, number>(); // "YYYY-MM-DDTHH" -> requests
const times = new Map<string, number[]>(); // url -> response times in microseconds

function analyze(line: string): void {
  lines++;
  const m = LINE.exec(line);
  const month = m === null ? undefined : MONTHS.get(m[4]);
  if (m === null || month === undefined) {
    malformed++;
    return;
  }
  // m: 1 ip, 2 user, 3 dd, 4 mon, 5 yyyy, 6 hh, 7 mi, 8 ss, 9 zone, 10 method, 11 target,
  //    12 protocol, 13 status, 14 bytes, 15 referer, 16 user agent, 17 response time
  ips.add(m[1]);
  statusClass[m[13].charCodeAt(0) - 48]++;
  if (m[14] !== "-") totalBytes += Number(m[14]);
  const key = `${m[5]}-${month}-${m[3]}T${m[6]}`;
  hours.set(key, (hours.get(key) ?? 0) + 1);
  const target = m[11];
  const q = target.indexOf("?");
  const url = q < 0 ? target : target.slice(0, q);
  let bucket = times.get(url);
  if (bucket === undefined) times.set(url, (bucket = []));
  bucket.push(Number(m[17]));
}

const fd = openSync(process.argv[2], "r");
const buf = Buffer.allocUnsafe(CHUNK);
let carry = "";
for (;;) {
  const n = readSync(fd, buf, 0, CHUNK, null);
  if (n === 0) break;
  const text = carry + buf.toString("latin1", 0, n);
  let start = 0;
  for (let nl = text.indexOf("\n"); nl >= 0; nl = text.indexOf("\n", start)) {
    analyze(text.slice(start, nl));
    start = nl + 1;
  }
  carry = text.slice(start);
}
closeSync(fd);
if (carry !== "") analyze(carry); // the spec guarantees a final "\n"; be lenient anyway

const requests = lines - malformed;
const out = [`lines=${lines}`, `requests=${requests}`, `malformed=${malformed}`, `unique_ips=${ips.size}`, `bytes=${totalBytes}`];
for (let c = 1; c <= 5; c++) out.push(`status ${c}xx ${statusClass[c]} ${pct(statusClass[c], requests)}`);
for (const key of [...hours.keys()].sort()) out.push(`hour ${key} ${hours.get(key)}`);

const byUrl = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);
const byCount = [...times].sort((a, b) => b[1].length - a[1].length || byUrl(a[0], b[0]));
byCount.slice(0, 10).forEach(([url, ts], i) => out.push(`top_count ${i + 1} ${ts.length} ${url}`));

const p95: P95[] = [];
for (const [url, ts] of times) {
  if (ts.length < MIN_P95_REQUESTS) continue;
  ts.sort((a, b) => a - b);
  p95.push({ url, n: ts.length, p: ts[Math.floor((95 * ts.length + 99) / 100) - 1] }); // nearest rank ceil(0.95 n)
}
p95.sort((a, b) => b.p - a.p || byUrl(a.url, b.url));
p95.slice(0, 10).forEach((e, i) => out.push(`top_p95 ${i + 1} ${e.p} ${e.n} ${e.url}`));
console.log(out.join("\n"));
