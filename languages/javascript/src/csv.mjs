// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer in cents.
//
// Approach: none of the runtimes (Node.js, Deno, Bun) has a CSV reader in its standard library,
// so this is a hand-written RFC 4180 parser: a single pass over the text with charCodeAt and a
// two-state machine (outside / inside quotes). Unquoted fields are sliced straight out of the
// text; a quoted field is assembled from the slices between doubled quotes. Records end at
// CRLF (a bare LF or CR is accepted too); inside quotes, line breaks are field content.
// Money is kept in integer cents: unit_price "642.68" becomes 642 * 100 + 68.
//
// JavaScript notes: all numbers are doubles, but every total stays below 2^53 (the spec
// guarantees it), so integer arithmetic on them is exact. Category and customer names are
// ordered by their UTF-8 bytes (Buffer.compare), because `<` compares UTF-16 code units.

import { readFileSync } from "node:fs";
import { Buffer } from "node:buffer";
import process from "node:process";

const QUOTE = 34, COMMA = 44, CR = 13, LF = 10;

/** Calls onRecord(fields) for every record of an RFC 4180 document. */
function parseCsv(text, onRecord) {
  const n = text.length;
  let i = 0;
  while (i < n) {
    const fields = [];
    for (;;) {
      // One field starts at i.
      let value;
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

const text = readFileSync(process.argv[2], "utf8");
let col = null; // column name -> index, from the header
let rows = 0;
let multiline = 0;
const byCategory = new Map(); // category -> { rows, quantity, revenue }
const byCustomer = new Map(); // customer -> revenue

parseCsv(text, (rec) => {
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
});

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
