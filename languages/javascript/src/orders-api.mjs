// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up.
//
// Approach: node:http createServer (the runtimes' first-party HTTP server) with exact path
// matching, JSON.parse / JSON.stringify for bodies, and an fs file descriptor opened in append
// mode for the journal. A change applies itself to the in-memory state, then appends its
// journal line with writeSync (an unbuffered write() system call, so the line has reached the
// OS; no fsync), then answers. Orders are plain objects whose keys are created in the
// contract's field order, which JSON.stringify keeps.
//
// JavaScript notes: one event-loop thread runs each handler to completion, so taking the next
// id, changing the state and writing the journal line can never interleave with another
// request: ids stay dense and the journal order is the order of the changes, with no lock.
// JSON.parse turns 2, 2.0 and 2e0 into the same number, so a reviver uses the source text of
// each number (JSON.parse source text access, supported by V8 in Node and Deno and by
// JavaScriptCore in Bun) and wraps every number that is not written as a plain integer, which
// makes the integer checks reject it.

import { Buffer } from "node:buffer";
import { existsSync, openSync, readFileSync, writeSync } from "node:fs";
import { createServer } from "node:http";
import process from "node:process";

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
/** Parses a request body; returns undefined if it is not valid JSON. */
function parseJson(body) {
  try {
    return JSON.parse(body.toString("utf8"), reviveNumbers);
  } catch {
    return undefined;
  }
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

function reply(res, status, type, text, location = undefined) {
  const headers = { "Content-Type": type, "Content-Length": Buffer.byteLength(text) };
  if (location !== undefined) headers.Location = location;
  res.writeHead(status, headers);
  res.end(text);
}
const json = (res, status, obj, location) => reply(res, status, "application/json", JSON.stringify(obj), location);
const error = (res, status, code) => json(res, status, { error: code });

function handle(req, res, path, query, body) {
  const segs = path.split("/");
  if (req.method === "GET") {
    if (path === "/shutdown") {
      res.writeHead(200, { "Content-Type": "text/plain", "Content-Length": 3 });
      res.end("bye", () => process.exit(0));
      setTimeout(() => process.exit(0), 200); // Deno's node:http may skip the end() callback
      return;
    }
    if (segs.length === 3 && segs[1] === "orders") {
      const order = orders.get(pathId(segs[2]));
      return order === undefined ? error(res, 404, "not_found") : json(res, 200, order);
    }
    if (segs.length === 4 && segs[1] === "customers" && segs[3] === "orders") {
      const cid = pathId(segs[2]);
      if (!customerIds.has(cid)) return error(res, 404, "not_found");
      let limit = "10";
      for (const [k, v] of new URLSearchParams(query)) if (k === "limit") limit = v; // last one wins
      if (!/^[0-9]+$/.test(limit) || Number(limit) < 1 || Number(limit) > 100) return error(res, 400, "bad_request");
      const ids = byCustomer.get(cid) ?? [];
      const list = ids.slice(Math.max(0, ids.length - Number(limit))).reverse().map((id) => orders.get(id));
      return json(res, 200, { customer_id: cid, orders: list });
    }
  } else if (req.method === "POST" && path === "/orders") {
    const checked = checkOrder(parseJson(body));
    if (Array.isArray(checked)) return error(res, checked[0], checked[1]);
    const lines = checked.lines.map((l) => ({ sku: l.sku, qty: l.qty }));
    const order = { id: nextId, customer_id: checked.customer_id, status: "new", lines, total_qty: lines.reduce((s, l) => s + l.qty, 0) };
    applyCreate(order);
    writeJournal({ op: "create", order });
    return json(res, 201, order, `/orders/${order.id}`);
  } else if (req.method === "PATCH" && segs.length === 3 && segs[1] === "orders") {
    const id = pathId(segs[2]);
    const order = orders.get(id);
    if (order === undefined) return error(res, 404, "not_found");
    const patch = parseJson(body);
    const status = isObject(patch) ? patch.status : undefined;
    if (typeof status !== "string" || !STATUSES.has(status)) return error(res, 400, "bad_request");
    if (!TRANSITIONS.has(`${order.status}>${status}`)) return error(res, 409, "invalid_transition");
    order.status = status;
    writeJournal({ op: "status", id, status });
    return json(res, 200, order);
  }
  error(res, 404, "not_found"); // anything else, including other methods (body already read)
}

const server = createServer((req, res) => {
  const target = req.url ?? "/";
  const q = target.indexOf("?");
  const path = q < 0 ? target : target.slice(0, q);
  const query = q < 0 ? "" : target.slice(q + 1);
  const chunks = [];
  req.on("data", (c) => chunks.push(c));
  req.on("end", () => handle(req, res, path, query, Buffer.concat(chunks)));
});
server.listen(Number(portText), "127.0.0.1");
