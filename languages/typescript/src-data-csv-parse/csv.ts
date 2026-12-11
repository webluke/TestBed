// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer in cents.
// Third-party variant: csv-parse 7.0.3 (npm, MIT, no dependencies; it ships its own type
// definitions) instead of the hand-written parser of the standard-library source.
//
// Approach: the file is streamed (fs.createReadStream) into csv-parse's stream parser and the
// records are taken with its documented `readable` + read() loop, so memory stays bounded. With
// the default options csv-parse is an RFC 4180 reader: quoted fields may hold commas, doubled
// quotes and line breaks, the record delimiter is detected from the first one in the file
// (CRLF here), and every record is an array of strings. Money is kept in integer cents:
// unit_price "642.68" becomes 642 * 100 + 68.
//
// TypeScript notes: `number` is a double, but every total stays below 2^53 (the spec guarantees
// it), so integer arithmetic on it is exact. Category and customer names are ordered by their
// UTF-8 bytes (Buffer.compare), because `<` compares UTF-16 code units.

import { Buffer } from "node:buffer";
import { createReadStream } from "node:fs";
import process from "node:process";
import { finished } from "node:stream/promises";
import { parse } from "csv-parse";

interface CategoryTotals {
  rows: number;
  quantity: number;
  revenue: number;
}

function cents(price: string): number {
  const dot = price.indexOf(".");
  return Number(price.slice(0, dot)) * 100 + Number(price.slice(dot + 1));
}

function money(c: number): string {
  return `${Math.floor(c / 100)}.${String(c % 100).padStart(2, "0")}`;
}

function byBytes(a: string, b: string): number {
  return Buffer.compare(Buffer.from(a, "utf8"), Buffer.from(b, "utf8"));
}

let seenHeader = false;
let ci = 0, qi = 0, pi = 0, ui = 0, mi = 0; // column indexes, from the header
let rows = 0;
let multiline = 0;
const byCategory = new Map<string, CategoryTotals>();
const byCustomer = new Map<string, number>();

function onRecord(rec: string[]): void {
  if (!seenHeader) {
    seenHeader = true;
    const index = (name: string): number => {
      const i = rec.indexOf(name);
      if (i < 0) throw new Error(`missing column ${name}`);
      return i;
    };
    [ci, qi, pi, ui, mi] = ["category", "quantity", "unit_price", "customer", "comment"].map(index);
    return;
  }
  rows++;
  const comment = rec[mi];
  if (comment.includes("\n") || comment.includes("\r")) multiline++;
  const qty = Number(rec[qi]);
  const revenue = qty * cents(rec[pi]);
  const cat = rec[ci];
  let agg = byCategory.get(cat);
  if (agg === undefined) byCategory.set(cat, (agg = { rows: 0, quantity: 0, revenue: 0 }));
  agg.rows++;
  agg.quantity += qty;
  agg.revenue += revenue;
  const customer = rec[ui];
  byCustomer.set(customer, (byCustomer.get(customer) ?? 0) + revenue);
}

const parser = createReadStream(process.argv[2]).pipe(parse());
parser.on("readable", () => {
  let rec: string[] | null;
  while ((rec = parser.read()) !== null) onRecord(rec);
});
await finished(parser);

const out: string[] = [`rows=${rows}`, `multiline=${multiline}`];
for (const [cat, a] of [...byCategory].sort((x, y) => byBytes(x[0], y[0]))) {
  out.push(`${cat}|${a.rows}|${a.quantity}|${money(a.revenue)}`);
}
let bestName = "";
let bestRevenue = -1;
for (const [name, revenue] of byCustomer) {
  if (revenue > bestRevenue || (revenue === bestRevenue && byBytes(name, bestName) < 0)) {
    bestName = name;
    bestRevenue = revenue;
  }
}
out.push(`top_customer=${bestName}|${money(bestRevenue)}`);
console.log(out.join("\n"));
