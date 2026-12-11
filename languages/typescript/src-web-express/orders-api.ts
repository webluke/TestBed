// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up, written with the Express web framework.
// Third-party variant: Express 5.3.0 (npm, MIT, 65 packages with its dependencies).
//
// Approach: an Express app with case-sensitive, strict routing and route parameters for the
// ids (checked to be decimal digits in the handlers). Bodies are parsed by express.json for
// every content type, with a JSON.parse reviver that sees each number's source text (JSON.parse
// source text access) and wraps every number that is not written as a plain integer, which
// makes the integer checks reject 2.0 or 2e0. A parse error does not answer the request at
// once: an error handler marks the body as invalid and routing goes on, so an unknown order is
// still 404 before a bad PATCH body is 400. Responses go out through res.json (JSON.stringify
// keeps the contract's field order, since orders are created in that order). The journal is an
// fs file descriptor opened in append mode; each change appends its line with writeSync (an
// unbuffered write() system call, so the line has reached the OS; no fsync) before answering.
// ETag and X-Powered-By are switched off.
//
// TypeScript notes: Request, Response and NextFunction are imported from "express" with inline
// `type` modifiers, which Node's type stripping (and Deno and Bun) erase at load time, so the
// program needs no type package to run; @types/express would only be needed for deno check.
// One event-loop thread runs each handler to completion, so taking the next id, changing the
// state and writing the journal line can never interleave with another request: ids stay dense
// and the journal order is the order of the changes, with no lock.

import { existsSync, openSync, readFileSync, writeSync } from "node:fs";
import process from "node:process";
import express, { type NextFunction, type Request, type Response } from "express";

type Status = "new" | "paid" | "shipped" | "cancelled";
interface OrderLine { sku: string; qty: number }
interface Order {
  id: number;
  customer_id: number;
  status: Status;
  lines: OrderLine[];
  total_qty: number;
}
type JournalEntry = { op: "create"; order: Order } | { op: "status"; id: number; status: Status };
interface OrderRequest { customer_id: number; lines: OrderLine[] }

const SKU = /^[A-Z]{3}-[0-9]{4}$/;
const STATUSES: ReadonlySet<string> = new Set<Status>(["new", "paid", "shipped", "cancelled"]);
const TRANSITIONS: ReadonlySet<string> = new Set(["new>paid", "paid>shipped", "new>cancelled"]);

/** A JSON number written with a fraction or an exponent (not an integer in this contract). */
class NonInteger {
  readonly value: number;
  constructor(value: number) {
    this.value = value;
  }
}
type Reviver = (key: string, value: unknown, context: { source?: string }) => unknown;
const reviveNumbers: Reviver = (_key, value, context) =>
  typeof value === "number" && !/^-?(0|[1-9][0-9]*)$/.test(context.source ?? "") ? new NonInteger(value) : value;

const isInt = (v: unknown): v is number => typeof v === "number"; // NonInteger and booleans fail
const isObject = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v) && !(v instanceof NonInteger);

const [portText, customersPath, journalPath] = process.argv.slice(2, 5);
const customersFile: { customers: { id: number }[] } = JSON.parse(readFileSync(customersPath, "utf8"));
const customerIds = new Set<number>(customersFile.customers.map((c) => c.id));
const orders = new Map<number, Order>();
const byCustomer = new Map<number, number[]>(); // customer id -> order ids, ascending
let nextId = 1;

function applyCreate(order: Order): void {
  orders.set(order.id, order);
  let list = byCustomer.get(order.customer_id);
  if (list === undefined) byCustomer.set(order.customer_id, (list = []));
  list.push(order.id);
  if (order.id >= nextId) nextId = order.id + 1;
}

// Replay the journal; a last line without "\n" is ignored.
if (existsSync(journalPath)) {
  const lines = readFileSync(journalPath, "utf8").split("\n");
  lines.pop();
  for (const line of lines) {
    const entry: JournalEntry = JSON.parse(line);
    if (entry.op === "create") applyCreate(entry.order);
    else orders.get(entry.id)!.status = entry.status;
  }
}
const journal = openSync(journalPath, "a");
const writeJournal = (entry: JournalEntry): void => {
  writeSync(journal, `${JSON.stringify(entry)}\n`);
};

/** Validates a POST /orders body: returns [status, error code] or the request. */
function checkOrder(req: unknown): [number, string] | OrderRequest {
  if (!isObject(req) || !isInt(req.customer_id) || !Array.isArray(req.lines)) return [400, "bad_request"];
  const lines: OrderLine[] = [];
  for (const line of req.lines as unknown[]) {
    if (!isObject(line) || typeof line.sku !== "string" || !isInt(line.qty)) return [400, "bad_request"];
    lines.push({ sku: line.sku, qty: line.qty });
  }
  if (!customerIds.has(req.customer_id)) return [422, "unknown_customer"];
  if (lines.length < 1 || lines.length > 50) return [422, "invalid_lines"];
  for (const line of lines) {
    if (!SKU.test(line.sku)) return [422, "invalid_sku"];
    if (line.qty < 1 || line.qty > 999) return [422, "invalid_qty"];
  }
  return { customer_id: req.customer_id, lines };
}

/** The id in a path segment if it is a decimal integer, else -1 (never a valid id). */
const pathId = (text: string): number => (/^[0-9]+$/.test(text) ? Number(text) : -1);
/** The last value of a query key (a repeated key is an array). */
function last(v: unknown): string | undefined {
  const x = Array.isArray(v) ? v[v.length - 1] : v;
  return typeof x === "string" ? x : undefined;
}
/** The parsed body; undefined if it was not valid JSON (see the error handler below). */
const INVALID = Symbol("invalid JSON");
const bodyOf = (req: Request): unknown => (req.body === INVALID ? undefined : req.body);

const error = (res: Response, status: number, code: string): void => void res.status(status).json({ error: code });
const notFound = (res: Response): void => error(res, 404, "not_found");

const app = express();
app.set("case sensitive routing", true);
app.set("strict routing", true);
app.set("etag", false);
app.set("x-powered-by", false);

// Every body is read and parsed as JSON, whatever its Content-Type ("strict: false" lets a bare
// number or string through, so the "not an object" check below decides that case).
app.use(express.json({ type: () => true, strict: false, reviver: reviveNumbers as (key: string, value: unknown) => unknown }));
app.use((err: { type?: string }, req: Request, _res: Response, next: NextFunction): void => {
  if (err.type !== "entity.parse.failed") return next(err);
  req.body = INVALID;
  next();
});

app.get("/shutdown", (_req: Request, res: Response): void => {
  res.on("finish", () => process.exit(0));
  res.type("text/plain").send("bye");
  setTimeout(() => process.exit(0), 200); // Deno's node:http may not emit "finish"
});

app.get("/orders/:id", (req: Request, res: Response): void => {
  const order = orders.get(pathId(String(req.params.id)));
  if (order === undefined) return notFound(res);
  res.json(order);
});

app.get("/customers/:id/orders", (req: Request, res: Response): void => {
  const cid = pathId(String(req.params.id));
  if (!customerIds.has(cid)) return notFound(res);
  const limit = last(req.query.limit) ?? "10";
  if (!/^[0-9]+$/.test(limit) || Number(limit) < 1 || Number(limit) > 100) return error(res, 400, "bad_request");
  const ids = byCustomer.get(cid) ?? [];
  const list = ids.slice(Math.max(0, ids.length - Number(limit))).reverse().map((id) => orders.get(id)!);
  res.json({ customer_id: cid, orders: list });
});

app.post("/orders", (req: Request, res: Response): void => {
  const checked = checkOrder(bodyOf(req));
  if (Array.isArray(checked)) return error(res, checked[0], checked[1]);
  const order: Order = {
    id: nextId,
    customer_id: checked.customer_id,
    status: "new",
    lines: checked.lines,
    total_qty: checked.lines.reduce((s, l) => s + l.qty, 0),
  };
  applyCreate(order);
  writeJournal({ op: "create", order });
  res.status(201).location(`/orders/${order.id}`).json(order);
});

app.patch("/orders/:id", (req: Request, res: Response): void => {
  const id = pathId(String(req.params.id));
  const order = orders.get(id);
  if (order === undefined) return notFound(res);
  const patch = bodyOf(req);
  const status = isObject(patch) ? patch.status : undefined;
  if (typeof status !== "string" || !STATUSES.has(status)) return error(res, 400, "bad_request");
  if (!TRANSITIONS.has(`${order.status}>${status}`)) return error(res, 409, "invalid_transition");
  order.status = status as Status;
  writeJournal({ op: "status", id, status: order.status });
  res.json(order);
});

// Anything else, including other methods (their body has been read by express.json).
app.use((_req: Request, res: Response): void => notFound(res));

app.listen(Number(portText), "127.0.0.1");
