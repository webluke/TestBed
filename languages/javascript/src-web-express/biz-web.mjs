// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// urlencoded posts, 303 after a save, 422 with errors), written with the Express web framework.
// Third-party variant: Express 5.3.0 (npm, MIT, 65 packages with its dependencies).
//
// Approach: an Express app with case-sensitive, strict routing (no trailing-slash or case
// folding, as the contract wants exact paths) and route parameters for the customer id, which
// the handlers check to be decimal digits (anything else falls through to the 404 handler).
// Query strings come from req.query (Express 5's "simple" parser, node:querystring); form posts
// are decoded by express.urlencoded (extended: false, which is the qs package with nesting
// off, so "a[b]" stays a plain key): pairs on "&", key/value on the first "=", "+" as a space,
// %XX bytes as UTF-8. A repeated key arrives as an array, and its last element is used. Templates are template literals with a small HTML
// escaper (& < > " '), shared with the standard-library source. A first middleware answers 404
// to every method other than GET and POST after reading its body (Express would otherwise
// answer HEAD through the GET routes). ETag and X-Powered-By are switched off.
//
// JavaScript notes: one event-loop thread runs each handler to completion, so state cannot be
// corrupted by concurrent requests. Names are validated in code points (a surrogate pair counts
// once). res.send sets Content-Length in bytes and "text/html; charset=utf-8" for .type("html").
// On /shutdown the response is sent ("finish"), then the process exits; as in the
// standard-library source there is a short fallback exit for Deno's node:http layer.

import { readFileSync } from "node:fs";
import process from "node:process";
import express from "express";

const PAGE_SIZE = 50;
const MESSAGES = {
  name: "Name must be 1 to 100 characters.",
  email: "Email must look like name@example.com.",
  credit_limit: "Credit limit must be a whole number from 0 to 1000000.",
};
const ESCAPES = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" };
const escape = (s) => s.replace(/[&<>"']/g, (c) => ESCAPES[c]);

/** Number of Unicode code points (a surrogate pair counts once). */
function codePoints(s) {
  let n = 0;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 0xdc00 || c > 0xdfff || i === 0 || (s.charCodeAt(i - 1) & 0xfc00) !== 0xd800) n++;
  }
  return n;
}

/** The shared rules of biz-desktop and biz-web; returns the failing fields in order. */
function validate(v) {
  const errors = [];
  const len = codePoints(v.name);
  if (len < 1 || len > 100) errors.push("name");
  const at = v.email.indexOf("@");
  const domain = v.email.slice(at + 1);
  if (at < 1 || v.email.indexOf("@", at + 1) >= 0 || !domain.slice(1, -1).includes(".")) errors.push("email");
  if (!/^[0-9]{1,7}$/.test(v.credit_limit) || Number(v.credit_limit) > 1000000) errors.push("credit_limit");
  return errors;
}

const customers = new Map(); // id -> record (the seven fields)
const ids = [];
for (const c of JSON.parse(readFileSync(process.argv[3], "utf8")).customers) customers.set(c.id, c);
ids.push(...[...customers.keys()].sort((a, b) => a - b));
const pages = Math.ceil(ids.length / PAGE_SIZE);

function listPage(page) {
  const rows = ids.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE).map((id) => {
    const c = customers.get(id);
    return `<tr data-id="${c.id}"><td data-field="name">${escape(c.name)}</td>` +
      `<td data-field="email">${escape(c.email)}</td>` +
      `<td data-field="credit_limit">${c.credit_limit}</td>` +
      `<td data-field="active">${c.active ? "yes" : "no"}</td>` +
      `<td><a href="/customers/${c.id}/edit">Edit</a></td></tr>`;
  });
  const nav = [];
  if (page > 1) nav.push(`<a href="/?page=${page - 1}">Previous</a>`);
  if (page < pages) nav.push(`<a href="/?page=${page + 1}">Next</a>`);
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head><body>
<h1>Customers</h1>
<table data-page="${page}" data-pages="${pages}" data-total="${ids.length}">
<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
${rows.join("\n")}
</table>
<p>${nav.join(" ")}</p>
</body></html>
`;
}

/** v holds the six form values: credit_limit as text, active as a boolean. */
function editPage(id, v, saved = false, errors = []) {
  const parts = [`<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Edit customer ${id}</title></head><body>
<h1>Customer ${id}</h1>
`];
  if (saved) parts.push(`<p data-saved="1">Saved</p>\n`);
  if (errors.length > 0) {
    const items = errors.map((f) => `<li data-error="${f}">${MESSAGES[f]}</li>`).join("\n");
    parts.push(`<ul data-errors="${errors.length}">\n${items}\n</ul>\n`);
  }
  parts.push(`<form method="post" action="/customers/${id}">
<label>Name <input type="text" name="name" value="${escape(v.name)}"></label><br>
<label>Email <input type="text" name="email" value="${escape(v.email)}"></label><br>
<label>Phone <input type="text" name="phone" value="${escape(v.phone)}"></label><br>
<label>Credit limit <input type="text" name="credit_limit" value="${escape(v.credit_limit)}"></label><br>
<label><input type="checkbox" name="active" value="1"${v.active ? " checked" : ""}> Active</label><br>
<label>Notes <textarea name="notes">${escape(v.notes)}</textarea></label><br>
<button type="submit">Save</button>
</form>
<p><a href="/">Back to the list</a></p>
</body></html>
`);
  return parts.join("");
}

const recordValues = (c) => ({ name: c.name, email: c.email, phone: c.phone, credit_limit: String(c.credit_limit), active: c.active, notes: c.notes });

/** The last value of a query or form key (a repeated key is an array); undefined if absent. */
const last = (v) => (Array.isArray(v) ? v[v.length - 1] : v);

/** The customer id in a path segment, if it is a decimal integer of an existing customer. */
function parseId(text) {
  if (!/^[0-9]+$/.test(text)) return null;
  const id = Number(text);
  return customers.has(id) ? id : null;
}

const html = (res, status, body) => res.status(status).type("html").send(body);
const notFound = (res) => res.status(404).type("text/plain").send("Not Found");

const app = express();
app.set("case sensitive routing", true);
app.set("strict routing", true);
app.set("etag", false);
app.set("x-powered-by", false);

// Any method other than GET and POST: read and discard the body, then 404.
app.use((req, res, next) => {
  if (req.method === "GET" || req.method === "POST") return next();
  req.resume();
  req.on("end", () => notFound(res));
});

app.get("/", (req, res, next) => {
  const p = last(req.query.page) ?? "1";
  if (typeof p === "string" && /^[0-9]+$/.test(p) && Number(p) >= 1 && Number(p) <= pages) return html(res, 200, listPage(Number(p)));
  next();
});

app.get("/customers/:id/edit", (req, res, next) => {
  const id = parseId(req.params.id);
  if (id === null) return next();
  html(res, 200, editPage(id, recordValues(customers.get(id)), last(req.query.saved) === "1"));
});

app.post("/customers/:id", express.urlencoded({ extended: false }), (req, res, next) => {
  const id = parseId(req.params.id);
  if (id === null) return next();
  const form = req.body ?? {};
  const v = {};
  for (const k of ["name", "email", "phone", "credit_limit", "notes"]) v[k] = last(form[k]) ?? "";
  v.active = form.active !== undefined;
  const errors = validate(v);
  if (errors.length > 0) return html(res, 422, editPage(id, v, false, errors));
  customers.set(id, { id, name: v.name, email: v.email, phone: v.phone, credit_limit: Number(v.credit_limit), active: v.active, notes: v.notes });
  res.status(303).location(`/customers/${id}/edit?saved=1`).set("Content-Length", "0").end();
});

app.get("/shutdown", (_req, res) => {
  res.on("finish", () => {
    server.close();
    process.exit(0);
  });
  res.type("text/plain").send("bye");
  setTimeout(() => process.exit(0), 200); // see the header comment (Deno)
});

// Anything else, including a POST to an unknown path: read what is left of the body, then 404.
app.use((req, res) => {
  if (req.readableEnded) return notFound(res);
  req.resume();
  req.on("end", () => notFound(res));
});

const server = app.listen(Number(process.argv[2]), "127.0.0.1");
