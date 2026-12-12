// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up, written with the Fastify web framework.
// Third-party variant: Fastify 5.12 (npm, MIT, OpenJS Foundation).
//
// Approach: a Fastify instance with exact routing (find-my-way's defaults) and route parameters
// for the ids (checked to be decimal digits in the handlers). Fastify's own JSON body parser is
// replaced by one that hands every body over as a string, for every content type: Fastify would
// answer an invalid body with 400 before routing, but the contract checks an unknown order (404)
// before a bad PATCH body (400). The handlers parse the text with JSON.parse and a reviver that
// sees each number's source text (JSON.parse source text access) and wraps every number that is
// not written as a plain integer, which makes the integer checks reject 2.0 or 2e0. Responses
// are objects that Fastify serializes with JSON.stringify (the contract's field order, since
// orders are created in that order). The journal is an fs file descriptor opened in append mode;
// each change appends its line with writeSync (an unbuffered write() system call, so the line
// has reached the OS; no fsync) before answering. Automatic HEAD routes are off and other
// methods go to the not-found handler: 404 {"error":"not_found"}.
//
// JavaScript notes: one event-loop thread runs each handler to completion, so taking the next
// id, changing the state and writing the journal line can never interleave with another
// request: ids stay dense and the journal order is the order of the changes, with no lock.

import { existsSync, openSync, readFileSync, writeSync } from "node:fs";
import process from "node:process";
import Fastify from "fastify";

const SKU = /^[A-Z]{3}-[0-9]{4}$/;
const STATUSES = new Set(["new", "paid", "shipped", "cancelled"]);
const TRANSITIONS = new Set(["new>paid", "paid>shipped", "new>cancelled"]);

/** A JSON number written with a fraction or an exponent (not an integer in this contract). */
class NonInteger {
  constructor(value) {
    this.value = value;
  }
}
function reviveNumbers(_key, value, context) {
  if (typeof value === "number" && !/^-?(0|[1-9][0-9]*)$/.test(context.source)) return new NonInteger(value);
  return value;
}
const isInt = (v) => typeof v === "number"; // NonInteger instances and booleans are not numbers
const isObject = (v) => typeof v === "object" && v !== null && !Array.isArray(v) && !(v instanceof NonInteger);

const [portText, customersPath, journalPath] = process.argv.slice(2, 5);
const customerIds = new Set(JSON.parse(readFileSync(customersPath, "utf8")).customers.map((c) => c.id));
const orders = new Map(); // id -> order
const byCustomer = new Map(); // customer id -> order ids, ascending
let nextId = 1;

function applyCreate(order) {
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
    const entry = JSON.parse(line);
    if (entry.op === "create") applyCreate(entry.order);
    else orders.get(entry.id).status = entry.status;
  }
}
const journal = openSync(journalPath, "a");
const writeJournal = (entry) => writeSync(journal, `${JSON.stringify(entry)}\n`);

/** Validates a POST /orders body: returns [status, error code] or the request. */
function checkOrder(req) {
  if (!isObject(req) || !isInt(req.customer_id) || !Array.isArray(req.lines)) return [400, "bad_request"];
  for (const line of req.lines) {
    if (!isObject(line) || typeof line.sku !== "string" || !isInt(line.qty)) return [400, "bad_request"];
  }
  if (!customerIds.has(req.customer_id)) return [422, "unknown_customer"];
  if (req.lines.length < 1 || req.lines.length > 50) return [422, "invalid_lines"];
  for (const line of req.lines) {
    if (!SKU.test(line.sku)) return [422, "invalid_sku"];
    if (line.qty < 1 || line.qty > 999) return [422, "invalid_qty"];
  }
  return req;
}

/** The id in a path segment if it is a decimal integer, else null. */
const pathId = (text) => (/^[0-9]+$/.test(text) ? Number(text) : null);
/** The last value of a query key (a repeated key is an array). */
const last = (v) => (Array.isArray(v) ? v[v.length - 1] : v);
/** The request body parsed as JSON; undefined if it is empty or not valid JSON. */
function bodyOf(req) {
  if (typeof req.body !== "string" || req.body === "") return undefined;
  try {
    return JSON.parse(req.body, reviveNumbers);
  } catch {
    return undefined;
  }
}

const error = (reply, status, code) => reply.code(status).send({ error: code });
const notFound = (reply) => error(reply, 404, "not_found");

const app = Fastify({ exposeHeadRoutes: false });
app.removeAllContentTypeParsers();
app.addContentTypeParser("*", { parseAs: "string" }, (_req, body, done) => done(null, body));

app.get("/shutdown", async (_req, reply) => {
  reply.raw.on("finish", () => process.exit(0));
  setTimeout(() => process.exit(0), 200); // Deno's node:http may not emit "finish"
  return reply.type("text/plain").send("bye");
});

app.get("/orders/:id", async (req, reply) => {
  const order = orders.get(pathId(req.params.id));
  if (order === undefined) return notFound(reply);
  return reply.send(order);
});

app.get("/customers/:id/orders", async (req, reply) => {
  const cid = pathId(req.params.id);
  if (!customerIds.has(cid)) return notFound(reply);
  const limit = last(req.query.limit) ?? "10";
  if (typeof limit !== "string" || !/^[0-9]+$/.test(limit) || Number(limit) < 1 || Number(limit) > 100) return error(reply, 400, "bad_request");
  const ids = byCustomer.get(cid) ?? [];
  const list = ids.slice(Math.max(0, ids.length - Number(limit))).reverse().map((id) => orders.get(id));
  return reply.send({ customer_id: cid, orders: list });
});

app.post("/orders", async (req, reply) => {
  const checked = checkOrder(bodyOf(req));
  if (Array.isArray(checked)) return error(reply, checked[0], checked[1]);
  const lines = checked.lines.map((l) => ({ sku: l.sku, qty: l.qty }));
  const order = { id: nextId, customer_id: checked.customer_id, status: "new", lines, total_qty: lines.reduce((s, l) => s + l.qty, 0) };
  applyCreate(order);
  writeJournal({ op: "create", order });
  return reply.code(201).header("location", `/orders/${order.id}`).send(order);
});

app.patch("/orders/:id", async (req, reply) => {
  const id = pathId(req.params.id);
  const order = orders.get(id);
  if (order === undefined) return notFound(reply);
  const patch = bodyOf(req);
  const status = isObject(patch) ? patch.status : undefined;
  if (typeof status !== "string" || !STATUSES.has(status)) return error(reply, 400, "bad_request");
  if (!TRANSITIONS.has(`${order.status}>${status}`)) return error(reply, 409, "invalid_transition");
  order.status = status;
  writeJournal({ op: "status", id, status });
  return reply.send(order);
});

// Anything else, including other methods (their body has been read by the parser above).
app.setNotFoundHandler(async (_req, reply) => notFound(reply));

await app.listen({ port: Number(portText), host: "127.0.0.1" });
