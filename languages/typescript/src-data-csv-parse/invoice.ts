// Task: invoice - a month-end invoice run with exact integer money.
// Third-party variant: csv-parse 7.0.3 (npm, MIT, no dependencies; it ships its own type
// definitions) reads the five input files instead of String.split.
//
// Approach: the four small files (customers, products, tax rates, discount tiers) are read with
// csv-parse's synchronous API (csv-parse/sync, header skipped with from_line: 2) into Maps and a
// tier array sorted by threshold, largest first. The orders file is streamed through csv-parse's
// stream parser (readable + read() loop); every accepted line is priced in ten-thousandths, its
// discount rounded half-up to 1/10000 and its amount rounded half-up to cents, then appended to
// its customer's list. Invoices are written in ascending customer id order through a small
// buffered writer.
//
// TypeScript notes: `number` is a double, but the spec keeps every intermediate value below
// 2^53, so integer arithmetic on it is exact; "div" is Math.floor of the quotient (all values
// are >= 0). Prices are split at the dot and parsed as two integers, never through a float.
// Customer ids are ASCII, so the default string sort (UTF-16 code units) is byte order.

import { closeSync, createReadStream, openSync, readFileSync, writeSync } from "node:fs";
import process from "node:process";
import { finished } from "node:stream/promises";
import { parse } from "csv-parse";
import { parse as parseSync } from "csv-parse/sync";

interface Customer { name: string; region: string }
interface Product { price4: number; cls: string }
interface Line {
  orderId: string;
  sku: string;
  qty: number;
  price4: number;
  bp: number;
  amount: number;
  cls: string;
}

/** The fields of every data row of a comma-separated file (the header line is skipped). */
function readRows(path: string): string[][] {
  return parseSync(readFileSync(path), { from_line: 2 });
}

/** "1907.4015" -> 19074015 (ten-thousandths), without floating-point parsing of the fraction. */
function parsePrice4(text: string): number {
  const dot = text.indexOf(".");
  return Number(text.slice(0, dot)) * 10000 + Number(text.slice(dot + 1));
}

const div = (a: number, b: number): number => Math.floor(a / b);
const cents = (c: number): string => `${div(c, 100)}.${String(c % 100).padStart(2, "0")}`;
const price = (p: number): string => `${div(p, 10000)}.${String(p % 10000).padStart(4, "0")}`;

/** Collects output text and writes it to the file in pieces of about 1 MB. */
class Writer {
  private readonly fd: number;
  private parts: string[] = [];
  private size = 0;
  constructor(path: string) {
    this.fd = openSync(path, "w");
  }
  write(s: string): void {
    this.parts.push(s);
    this.size += s.length;
    if (this.size > 1 << 20) this.flush();
  }
  flush(): void {
    writeSync(this.fd, this.parts.join(""));
    this.parts = [];
    this.size = 0;
  }
  close(): void {
    this.flush();
    closeSync(this.fd);
  }
}

const [customersPath, productsPath, ordersPath, taxPath, discountsPath, outPath] = process.argv.slice(2, 8);

const customers = new Map<string, Customer>();
for (const [id, name, region] of readRows(customersPath)) customers.set(id, { name, region });
const products = new Map<string, Product>();
for (const [sku, , priceText, cls] of readRows(productsPath)) products.set(sku, { price4: parsePrice4(priceText), cls });
const rates = new Map<string, number>(); // "DE|S" -> basis points
for (const [region, cls, bp] of readRows(taxPath)) rates.set(`${region}|${cls}`, Number(bp));
const tiers: [number, number][] = readRows(discountsPath).map(([q, bp]) => [Number(q), Number(bp)]);
tiers.sort((a, b) => b[0] - a[0]); // largest threshold first: the first match applies

function discountBp(qty: number): number {
  for (const [minQty, bp] of tiers) if (qty >= minQty) return bp;
  return 0;
}

const byCustomer = new Map<string, Line[]>(); // accepted lines in file order
let rejected = 0;
function onOrder([orderId, , cid, sku, qtyText]: string[]): void {
  const qty = Number(qtyText);
  const product = products.get(sku);
  if (!customers.has(cid) || product === undefined || !(qty >= 1 && qty <= 999)) {
    rejected++;
    return;
  }
  const bp = discountBp(qty);
  const gross4 = qty * product.price4;
  const discount4 = div(gross4 * bp + 5000, 10000); // half-up to ten-thousandths
  const amount = div(gross4 - discount4 + 50, 100); // half-up to cents
  let lines = byCustomer.get(cid);
  if (lines === undefined) byCustomer.set(cid, (lines = []));
  lines.push({ orderId, sku, qty, price4: product.price4, bp, amount, cls: product.cls });
}
const parser = createReadStream(ordersPath).pipe(parse({ from_line: 2 }));
parser.on("readable", () => {
  let rec: string[] | null;
  while ((rec = parser.read()) !== null) onOrder(rec);
});
await finished(parser);

const out = new Writer(outPath);
let nInvoices = 0, nLines = 0, gSub = 0, gTax = 0;
let largestId = "", largestTotal = -1;
for (const cid of [...byCustomer.keys()].sort()) {
  const { name, region } = customers.get(cid)!;
  const lines = byCustomer.get(cid)!;
  nInvoices++;
  out.write(`INVOICE|${nInvoices}|${cid}|${name}|${region}\n`);
  let taxableS = 0, taxableR = 0;
  for (const l of lines) {
    out.write(`LINE|${l.orderId}|${l.sku}|${l.qty}|${price(l.price4)}|${l.bp}|${cents(l.amount)}\n`);
    if (l.cls === "S") taxableS += l.amount;
    else taxableR += l.amount;
  }
  nLines += lines.length;
  const subtotal = taxableS + taxableR;
  const rateS = rates.get(`${region}|S`)!, rateR = rates.get(`${region}|R`)!;
  const taxS = div(taxableS * rateS + 5000, 10000); // half-up to cents, per class
  const taxR = div(taxableR * rateR + 5000, 10000);
  const tax = taxS + taxR, total = subtotal + tax;
  out.write(`SUBTOTAL|${cents(subtotal)}\nTAX|S|${rateS}|${cents(taxableS)}|${cents(taxS)}\n` +
    `TAX|R|${rateR}|${cents(taxableR)}|${cents(taxR)}\nTOTAL|${cents(total)}\nEND\n`);
  gSub += subtotal;
  gTax += tax;
  if (total > largestTotal) { // ascending ids: the first (lowest) id wins ties
    largestId = cid;
    largestTotal = total;
  }
}
out.write(`GRAND|${nInvoices}|${nLines}|${cents(gSub)}|${cents(gTax)}|${cents(gSub + gTax)}\n`);
out.close();

console.log([
  `customers=${customers.size}`,
  `invoices=${nInvoices}`,
  `lines=${nLines}`,
  `rejected=${rejected}`,
  `subtotal=${cents(gSub)}`,
  `tax=${cents(gTax)}`,
  `total=${cents(gSub + gTax)}`,
  `largest=${largestId}|${cents(largestTotal)}`,
].join("\n"));
