// Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
//
// Approach: the built-in JSON object does both directions: JSON.parse on the whole file (read as
// UTF-8), plain loops for the aggregates, a Map for the city counts and a Set for the tags, then
// JSON.stringify for the output file.
//
// JavaScript notes: strings are UTF-16, so `length` counts code units and a surrogate pair
// (an emoji) counts as 2. note_codepoints therefore subtracts one per high surrogate. JSON.parse
// already combines `😀` escapes into such a pair. The `<` operator also compares UTF-16
// code units, which differs from code-point order for characters above U+FFFF, so city names are
// tie-broken by comparing their UTF-8 bytes (Buffer.compare), which is code-point order.

import { readFileSync, writeFileSync } from "node:fs";
import { Buffer } from "node:buffer";
import process from "node:process";

function codePoints(s) {
  let n = s.length;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff) n--; // high surrogate: this and the next unit are one code point
  }
  return n;
}

function byCodePoint(a, b) {
  return Buffer.compare(Buffer.from(a, "utf8"), Buffer.from(b, "utf8"));
}

const [src, dst] = process.argv.slice(2);
const records = JSON.parse(readFileSync(src, "utf8")).records;

let active = 0;
let scoreSum = 0;
let noteCodePoints = 0;
const tags = new Set();
const cities = new Map();
for (const r of records) {
  if (r.active === true) active++;
  scoreSum += r.score;
  for (const t of r.tags) tags.add(t);
  if (r.notes !== null) noteCodePoints += codePoints(r.notes);
  const city = r.address.city;
  cities.set(city, (cities.get(city) ?? 0) + 1);
}
const topCities = [...cities].sort((x, y) => y[1] - x[1] || byCodePoint(x[0], y[0])).slice(0, 5);

const picked = records
  .filter((r) => r.active === true && r.score >= 90)
  .sort((x, y) => y.score - x.score || x.id - y.id)
  .map((r) => ({ id: r.id, name: r.name, city: r.address.city, score: r.score }));
writeFileSync(dst, JSON.stringify(picked), "utf8");

const lines = [
  `records=${records.length}`,
  `active=${active}`,
  `score_sum=${scoreSum.toFixed(2)}`,
  `unique_tags=${tags.size}`,
  `note_codepoints=${noteCodePoints}`,
];
for (const [name, count] of topCities) lines.push(`city=${name} ${count}`);
console.log(lines.join("\n"));
