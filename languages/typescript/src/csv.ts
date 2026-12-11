// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer in cents.
//
// Approach: none of the runtimes (Node.js, Deno, Bun) has a CSV reader in its standard library,
// so this is a hand-written RFC 4180 parser: a single pass over the text with charCodeAt and a
// two-state machine (outside / inside quotes). Unquoted fields are sliced straight out of the
// text; a quoted field is assembled from the slices between doubled quotes. Records end at
// CRLF (a bare LF or CR is accepted too); inside quotes, line breaks are field content.
// Money is kept in integer cents: unit_price "642.68" becomes 642 * 100 + 68.
//
// TypeScript notes: `number` is a double, but every total stays below 2^53 (the spec guarantees
// it), so integer arithmetic on it is exact. Category and customer names are ordered by their
// UTF-8 bytes (Buffer.compare), because `<` compares UTF-16 code units.

import { readFileSync } from "node:fs";
import { Buffer } from "node:buffer";
import process from "node:process";

const QUOTE = 34, COMMA = 44, CR = 13, LF = 10;

interface CategoryTotals {
  rows: number;
  quantity: number;
  revenue: number;
}

/** Calls onRecord(fields) for every record of an RFC 4180 document. */
function parseCsv(text: string, onRecord: (fields: string[]) => void): void {
  const n = text.length;
  let i = 0;
  while (i < n) {
    const fields: string[] = [];
    for (;;) {
      // One field starts at i.
      let value: string;
      if (text.charCodeAt(i) === QUOTE) {
        let start = ++i;
        value = "";
        for (;;) {
          const q = text.indexOf('"', i);
          if (q < 0) throw new Error("unterminated quoted field");
          if (text.charCodeAt(q + 1) === QUOTE) { // doubled quote = one literal quote
            value += text.slice(start, q + 1);
            i = start = q + 2;
          } else {
            value += text.slice(start, q);
            i = q + 1;
            break;
          }
        }
      } else {
        const start = i;
        let c = text.charCodeAt(i);
        while (i < n && c !== COMMA && c !== CR && c !== LF) c = text.charCodeAt(++i);
        value = text.slice(start, i);
      }
      fields.push(value);
      const c = text.charCodeAt(i);
      if (c === COMMA) { i++; continue; }
      if (c === CR) i++;
      if (text.charCodeAt(i) === LF) i++;
      break; // end of record (or of the text)
    }
    onRecord(fields);
  }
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

const text = readFileSync(process.argv[2], "utf8");
let seenHeader = false;
let ci = 0, qi = 0, pi = 0, ui = 0, mi = 0; // column indexes, from the header
let rows = 0;
let multiline = 0;
const byCategory = new Map<string, CategoryTotals>();
const byCustomer = new Map<string, number>();

parseCsv(text, (rec) => {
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
});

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
