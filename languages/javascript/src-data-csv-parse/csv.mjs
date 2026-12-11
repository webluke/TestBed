// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer in cents.
// Third-party variant: csv-parse 7.0.3 (npm, MIT, no dependencies) instead of the hand-written
// parser of the standard-library source.
//
// Approach: the file is streamed (fs.createReadStream) into csv-parse's stream parser and the
// records are taken with its documented `readable` + read() loop, so memory stays bounded. With
// the default options csv-parse is an RFC 4180 reader: quoted fields may hold commas, doubled
// quotes and line breaks, the record delimiter is detected from the first one in the file
// (CRLF here), and every record is an array of strings. Money is kept in integer cents:
// unit_price "642.68" becomes 642 * 100 + 68.
//
// JavaScript notes: all numbers are doubles, but every total stays below 2^53 (the spec
// guarantees it), so integer arithmetic on them is exact. Category and customer names are
// ordered by their UTF-8 bytes (Buffer.compare), because `<` compares UTF-16 code units.

import { Buffer } from "node:buffer";
import { createReadStream } from "node:fs";
import process from "node:process";
import { finished } from "node:stream/promises";
import { parse } from "csv-parse";

function cents(price) {
  const dot = price.indexOf(".");
  return Number(price.slice(0, dot)) * 100 + Number(price.slice(dot + 1));
}

function money(c) {
  return `${Math.floor(c / 100)}.${String(c % 100).padStart(2, "0")}`;
}

function byBytes(a, b) {
  return Buffer.compare(Buffer.from(a, "utf8"), Buffer.from(b, "utf8"));
}

let col = null; // column name -> index, from the header
let rows = 0;
let multiline = 0;
const byCategory = new Map(); // category -> { rows, quantity, revenue }
const byCustomer = new Map(); // customer -> revenue

function onRecord(rec) {
  if (col === null) {
    col = Object.fromEntries(rec.map((name, idx) => [name, idx]));
    return;
  }
  rows++;
  const comment = rec[col.comment];
  if (comment.includes("\n") || comment.includes("\r")) multiline++;
  const qty = Number(rec[col.quantity]);
  const revenue = qty * cents(rec[col.unit_price]);
  const cat = rec[col.category];
  let agg = byCategory.get(cat);
  if (agg === undefined) byCategory.set(cat, (agg = { rows: 0, quantity: 0, revenue: 0 }));
  agg.rows++;
  agg.quantity += qty;
  agg.revenue += revenue;
  const customer = rec[col.customer];
  byCustomer.set(customer, (byCustomer.get(customer) ?? 0) + revenue);
}

const parser = createReadStream(process.argv[2]).pipe(parse());
parser.on("readable", () => {
  let rec;
  while ((rec = parser.read()) !== null) onRecord(rec);
});
await finished(parser);

const out = [`rows=${rows}`, `multiline=${multiline}`];
for (const cat of [...byCategory.keys()].sort(byBytes)) {
  const a = byCategory.get(cat);
  out.push(`${cat}|${a.rows}|${a.quantity}|${money(a.revenue)}`);
}
let best = null;
for (const [name, revenue] of byCustomer) {
  if (best === null || revenue > best[1] || (revenue === best[1] && byBytes(name, best[0]) < 0)) best = [name, revenue];
}
out.push(`top_customer=${best[0]}|${money(best[1])}`);
console.log(out.join("\n"));
