// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Approach: each formula is tokenised by a hand-written charCodeAt scanner and parsed by
// recursive descent (one function per grammar rule) into small node objects. The cells a
// formula mentions (refs and range members, in every IF branch) are its static dependencies.
// Cells are then evaluated in dependency order with Kahn's algorithm: an explicit queue, no
// recursion over cells, so the 10,000-long reference chain in the input cannot overflow the
// stack. Formula cells the queue never reaches are on, or downstream of, a cycle: #CYCLE.
//
// JavaScript notes: values are numbers (doubles) or one of the error strings "#CYCLE",
// "#DIV/0", "#NUM" (typeof tells them apart). Number literals are parsed with Number(), the
// correctly rounded decimal-to-double conversion; `^` is Math.pow. A cell is addressed by the
// integer key col * 2^26 + row (exact in a double). Output uses a hand-written %.10g:
// toExponential(9) rounds to 10 significant digits and gives the exponent, then the fixed or
// scientific form is chosen as C's %g does.

import { readFileSync } from "node:fs";
import process from "node:process";

const DIV0 = "#DIV/0", NUM = "#NUM", CYCLE = "#CYCLE";
const isErr = (v) => typeof v === "string";
const ROWS = 67108864; // 2^26: key = col * ROWS + row
const key = (col, row) => col * ROWS + row;

function colIndex(letters) {
  let n = 0;
  for (let i = 0; i < letters.length; i++) n = n * 26 + letters.charCodeAt(i) - 64;
  return n;
}

const isDigit = (c) => c >= 48 && c <= 57;
const isUpper = (c) => c >= 65 && c <= 90;

/** Splits a formula into tokens: {t:"n", v} {t:"ref", c, r} {t:"fn", name} {t:"op", op}. */
function tokenize(s) {
  const toks = [];
  let i = 0;
  const n = s.length;
  while (i < n) {
    const c = s.charCodeAt(i);
    if (c === 32) { i++; continue; }
    if (isDigit(c)) {
      const start = i;
      while (i < n && isDigit(s.charCodeAt(i))) i++;
      if (s.charCodeAt(i) === 46 && isDigit(s.charCodeAt(i + 1))) {
        i++;
        while (i < n && isDigit(s.charCodeAt(i))) i++;
      }
      toks.push({ t: "n", v: Number(s.slice(start, i)) });
    } else if (isUpper(c)) {
      const start = i;
      while (i < n && isUpper(s.charCodeAt(i))) i++;
      const letters = s.slice(start, i);
      if (isDigit(s.charCodeAt(i))) { // letters followed by digits: a cell reference
        const ds = i;
        while (i < n && isDigit(s.charCodeAt(i))) i++;
        toks.push({ t: "ref", c: colIndex(letters), r: Number(s.slice(ds, i)) });
      } else {
        toks.push({ t: "fn", name: letters }); // the parser checks that "(" follows
      }
    } else {
      const two = s.slice(i, i + 2);
      if (two === "<>" || two === "<=" || two === ">=") {
        toks.push({ t: "op", op: two });
        i += 2;
      } else if ("+-*/^(),:<>=".includes(s[i])) {
        toks.push({ t: "op", op: s[i] });
        i++;
      } else {
        throw new Error(`bad formula: ${s}`);
      }
    }
  }
  return toks;
}

/** Recursive-descent parser over the token list. Node shapes: {k:"n", v} {k:"ref", c, r}
 *  {k:"range", c1, r1, c2, r2} {k:"neg", a} {k:<op>, a, b} {k:"fn", name, args}. */
class Parser {
  constructor(text) {
    this.toks = tokenize(text);
    this.i = 0;
  }
  takeOp(...ops) {
    const t = this.toks[this.i];
    if (t !== undefined && t.t === "op" && ops.includes(t.op)) {
      this.i++;
      return t.op;
    }
    return null;
  }
  expect(op) {
    if (this.takeOp(op) === null) throw new Error(`expected ${op}`);
  }
  formula() {
    const node = this.compare();
    if (this.i !== this.toks.length) throw new Error("trailing tokens");
    return node;
  }
  compare() {
    const a = this.additive();
    const op = this.takeOp("<", ">", "<=", ">=", "=", "<>");
    return op === null ? a : { k: op, a, b: this.additive() };
  }
  additive() {
    let a = this.term();
    for (let op; (op = this.takeOp("+", "-")) !== null;) a = { k: op, a, b: this.term() };
    return a;
  }
  term() {
    let a = this.unary();
    for (let op; (op = this.takeOp("*", "/")) !== null;) a = { k: op, a, b: this.unary() };
    return a;
  }
  unary() {
    if (this.takeOp("-") !== null) return { k: "neg", a: this.unary() };
    return this.power();
  }
  power() {
    const base = this.primary();
    if (this.takeOp("^") !== null) return { k: "^", a: base, b: this.unary() }; // right-assoc
    return base;
  }
  primary() {
    const t = this.toks[this.i++];
    if (t === undefined) throw new Error("unexpected end of formula");
    if (t.t === "n") return { k: "n", v: t.v };
    if (t.t === "ref") return { k: "ref", c: t.c, r: t.r };
    if (t.t === "fn") {
      this.expect("(");
      const args = [this.argument()];
      while (this.takeOp(",") !== null) args.push(this.argument());
      this.expect(")");
      return { k: "fn", name: t.name, args };
    }
    if (t.op === "(") {
      const node = this.compare();
      this.expect(")");
      return node;
    }
    throw new Error(`unexpected token ${t.op}`);
  }
  argument() {
    const t = this.toks[this.i], colon = this.toks[this.i + 1], end = this.toks[this.i + 2];
    if (t?.t === "ref" && colon?.t === "op" && colon.op === ":" && end?.t === "ref") {
      this.i += 3;
      return { k: "range", c1: Math.min(t.c, end.c), r1: Math.min(t.r, end.r), c2: Math.max(t.c, end.c), r2: Math.max(t.r, end.r) };
    }
    return this.compare();
  }
}

/** C's %.10g, spelled out by the spec; -0 and 0 print as "0". */
function fmt(v) {
  if (isErr(v)) return v;
  if (v === 0) return "0";
  const e = v.toExponential(9); // rounded to 10 significant digits
  const ePos = e.indexOf("e");
  const x = Number(e.slice(ePos + 1));
  const strip = (s) => (s.includes(".") ? s.replace(/0+$/, "").replace(/\.$/, "") : s);
  if (x < -4 || x >= 10) {
    const exp = Math.abs(x) < 10 ? `0${Math.abs(x)}` : String(Math.abs(x));
    return `${strip(e.slice(0, ePos))}e${x < 0 ? "-" : "+"}${exp}`;
  }
  return strip(v.toFixed(9 - x));
}

// ---- read the sheet ----
const refs = [], cols = [], rows = [], raw = [];
const index = new Map(); // key(col, row) -> cell number (file position)
{
  const text = readFileSync(process.argv[2], "utf8");
  let start = 0;
  while (start < text.length) {
    let end = text.indexOf("\n", start);
    if (end < 0) end = text.length;
    const line = text.slice(start, end);
    start = end + 1;
    const eq = line.indexOf("=");
    const ref = line.slice(0, eq);
    let d = 0;
    while (isUpper(ref.charCodeAt(d))) d++;
    const col = colIndex(ref.slice(0, d)), row = Number(ref.slice(d));
    index.set(key(col, row), refs.length);
    refs.push(ref);
    cols.push(col);
    rows.push(row);
    raw.push(line.slice(eq + 1));
  }
}
const n = refs.length;
const values = new Array(n).fill(null);
const ast = new Array(n).fill(null);

/** The defined cells of a range in row-major order (rows top to bottom, columns left to right). */
function rangeCells(node) {
  const out = [];
  for (let r = node.r1; r <= node.r2; r++) {
    for (let c = node.c1; c <= node.c2; c++) {
      const j = index.get(key(c, r));
      if (j !== undefined) out.push(j);
    }
  }
  return out;
}

/** Adds every defined cell the expression mentions (in any IF branch) to `into`. */
function collect(node, into) {
  switch (node.k) {
    case "n": return;
    case "ref": {
      const j = index.get(key(node.c, node.r));
      if (j !== undefined) into.add(j);
      return;
    }
    case "range": for (const j of rangeCells(node)) into.add(j); return;
    case "fn": for (const a of node.args) collect(a, into); return;
    case "neg": collect(node.a, into); return;
    default: collect(node.a, into); collect(node.b, into);
  }
}

let formulas = 0;
const deps = new Array(n);
for (let i = 0; i < n; i++) {
  const content = raw[i];
  if (content.charCodeAt(0) === 61) { // "="
    formulas++;
    ast[i] = new Parser(content.slice(1)).formula();
    collect(ast[i], (deps[i] = new Set()));
  } else {
    values[i] = Number(content);
  }
}

const finite = (r) => (Number.isFinite(r) ? r : NUM);

function ev(node) {
  switch (node.k) {
    case "n": return node.v;
    case "ref": {
      const j = index.get(key(node.c, node.r));
      return j === undefined ? 0 : values[j];
    }
    case "neg": {
      const x = ev(node.a);
      return isErr(x) ? x : -x;
    }
    case "fn": return call(node.name, node.args);
  }
  const a = ev(node.a);
  if (isErr(a)) return a;
  const b = ev(node.b);
  if (isErr(b)) return b;
  switch (node.k) {
    case "+": return finite(a + b);
    case "-": return finite(a - b);
    case "*": return finite(a * b);
    case "/": return b === 0 ? DIV0 : finite(a / b);
    case "^": return finite(Math.pow(a, b));
    case "<": return a < b ? 1 : 0;
    case ">": return a > b ? 1 : 0;
    case "<=": return a <= b ? 1 : 0;
    case ">=": return a >= b ? 1 : 0;
    case "=": return a === b ? 1 : 0;
    case "<>": return a !== b ? 1 : 0;
  }
  throw new Error(`unknown operator ${node.k}`);
}

/** The numbers of SUM/AVG/MIN/MAX arguments in order, or the first error. */
function argValues(args) {
  const out = [];
  for (const a of args) {
    if (a.k === "range") {
      for (const j of rangeCells(a)) {
        const v = values[j];
        if (isErr(v)) return v;
        out.push(v);
      }
    } else {
      const v = ev(a);
      if (isErr(v)) return v;
      out.push(v);
    }
  }
  return out;
}

function call(name, args) {
  switch (name) {
    case "IF": {
      const c = ev(args[0]);
      if (isErr(c)) return c;
      return c !== 0 ? ev(args[1]) : ev(args[2]);
    }
    case "ABS": {
      const x = ev(args[0]);
      return isErr(x) ? x : Math.abs(x);
    }
    case "ROUND": {
      const x = ev(args[0]);
      if (isErr(x)) return x;
      const d = ev(args[1]);
      if (isErr(d)) return d;
      const k = Math.trunc(d);
      if (Math.abs(k) > 15) return NUM;
      const m = Math.pow(10, Math.abs(k)); // exact for 0..15
      const t = k >= 0 ? Math.abs(x) * m + 0.5 : Math.abs(x) / m + 0.5;
      if (!Number.isFinite(t)) return NUM;
      const r = k >= 0 ? Math.floor(t) / m : Math.floor(t) * m;
      return x < 0 ? -r : r;
    }
  }
  const vs = argValues(args);
  if (isErr(vs)) return vs;
  switch (name) {
    case "SUM":
    case "AVG": {
      let s = 0;
      for (const v of vs) s += v;
      if (name === "AVG") {
        if (vs.length === 0) return DIV0;
        s /= vs.length;
      }
      return finite(s);
    }
    case "MIN": return vs.length === 0 ? 0 : vs.reduce((m, v) => (v < m ? v : m));
    case "MAX": return vs.length === 0 ? 0 : vs.reduce((m, v) => (v > m ? v : m));
  }
  throw new Error(`unknown function ${name}`);
}

// ---- Kahn's algorithm over the formula cells ----
const waiting = new Int32Array(n);
const users = new Array(n);
for (let i = 0; i < n; i++) users[i] = [];
for (let i = 0; i < n; i++) {
  if (ast[i] === null) continue;
  for (const j of deps[i]) {
    if (ast[j] !== null) { // number cells are ready from the start
      waiting[i]++;
      users[j].push(i);
    }
  }
}
const queue = [];
for (let i = 0; i < n; i++) if (ast[i] !== null && waiting[i] === 0) queue.push(i);
for (let head = 0; head < queue.length; head++) {
  const i = queue[head];
  values[i] = ev(ast[i]);
  for (const u of users[i]) if (--waiting[u] === 0) queue.push(u);
}
let cycles = 0;
for (let i = 0; i < n; i++) {
  if (values[i] === null) {
    values[i] = CYCLE;
    cycles++;
  }
}

let errors = 0;
for (const v of values) if (isErr(v)) errors++;
const out = [`cells=${n}`, `formulas=${formulas}`, `errors=${errors}`, `cycles=${cycles}`];
for (let i = 0; i < n; i += 97) out.push(`cell ${refs[i]} ${fmt(values[i])}`);

// Column sums in ascending row order.
const byCol = new Map(); // col -> cell numbers
for (let i = 0; i < n; i++) {
  let list = byCol.get(cols[i]);
  if (list === undefined) byCol.set(cols[i], (list = []));
  list.push(i);
}
for (const c of [...byCol.keys()].sort((a, b) => a - b)) {
  const cells = byCol.get(c).sort((a, b) => rows[a] - rows[b]);
  let s = 0, errs = 0;
  for (const i of cells) {
    const v = values[i];
    if (isErr(v)) errs++;
    else s += v;
  }
  out.push(`col ${refs[cells[0]].match(/^[A-Z]+/)[0]} ${fmt(s)} ${errs}`);
}
console.log(out.join("\n"));
