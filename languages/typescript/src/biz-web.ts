// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// urlencoded posts, 303 after a save, 422 with errors).
//
// Approach: node:http createServer (the runtimes' first-party HTTP server; Deno and Bun run it
// through their node:http layers), one request handler with exact, case-sensitive path
// matching. Query strings and form bodies are decoded with the WHATWG URLSearchParams class,
// which decodes exactly as browsers encode (pairs on "&", key/value on the first "=", "+" as a
// space, %XX bytes as UTF-8); a repeated key keeps its last value. Templates are template
// literals with a small HTML escaper (& < > " '). Customers live in a Map loaded from the JSON
// file at start-up; a save replaces the whole record.
//
// TypeScript notes: one event-loop thread serves all connections, so a request handler always
// runs to completion and state cannot be corrupted by concurrent requests. Names are validated
// in code points: a string is UTF-16, so a surrogate pair is counted once. JSON.parse returns
// `any`; the customers file is assigned to a declared interface (the one unchecked spot).
// On /shutdown the response is flushed, then the process exits; as in the http task there is
// a short fallback exit, because Deno's node:http layer does not always run the end() callback.

import { Buffer } from "node:buffer";
import { readFileSync } from "node:fs";
import { createServer, type IncomingMessage, type OutgoingHttpHeaders, type ServerResponse } from "node:http";
import process from "node:process";

interface Customer {
  id: number;
  name: string;
  email: string;
  phone: string;
  credit_limit: number;
  active: boolean;
  notes: string;
}
/** The six editable values as a form holds them (credit_limit as text). */
interface FormValues {
  name: string;
  email: string;
  phone: string;
  credit_limit: string;
  active: boolean;
  notes: string;
}
type Field = "name" | "email" | "credit_limit";

const PAGE_SIZE = 50;
const MESSAGES: Record<Field, string> = {
  name: "Name must be 1 to 100 characters.",
  email: "Email must look like name@example.com.",
  credit_limit: "Credit limit must be a whole number from 0 to 1000000.",
};
const ESCAPES: Record<string, string> = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" };
const escape = (s: string): string => s.replace(/[&<>"']/g, (c) => ESCAPES[c]);

/** Number of Unicode code points (a surrogate pair counts once). */
function codePoints(s: string): number {
  let n = 0;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 0xdc00 || c > 0xdfff || i === 0 || (s.charCodeAt(i - 1) & 0xfc00) !== 0xd800) n++;
  }
  return n;
}

/** The shared rules of biz-desktop and biz-web; returns the failing fields in order. */
function validate(v: FormValues): Field[] {
  const errors: Field[] = [];
  const len = codePoints(v.name);
  if (len < 1 || len > 100) errors.push("name");
  const at = v.email.indexOf("@");
  const domain = v.email.slice(at + 1);
  if (at < 1 || v.email.indexOf("@", at + 1) >= 0 || !domain.slice(1, -1).includes(".")) errors.push("email");
  if (!/^[0-9]{1,7}$/.test(v.credit_limit) || Number(v.credit_limit) > 1000000) errors.push("credit_limit");
  return errors;
}

const customers = new Map<number, Customer>();
const file: { customers: Customer[] } = JSON.parse(readFileSync(process.argv[3], "utf8"));
for (const c of file.customers) customers.set(c.id, c);
const ids: number[] = [...customers.keys()].sort((a, b) => a - b);
const pages = Math.ceil(ids.length / PAGE_SIZE);

function listPage(page: number): string {
  const rows = ids.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE).map((id) => {
    const c = customers.get(id)!;
    return `<tr data-id="${c.id}"><td data-field="name">${escape(c.name)}</td>` +
      `<td data-field="email">${escape(c.email)}</td>` +
      `<td data-field="credit_limit">${c.credit_limit}</td>` +
      `<td data-field="active">${c.active ? "yes" : "no"}</td>` +
      `<td><a href="/customers/${c.id}/edit">Edit</a></td></tr>`;
  });
  const nav: string[] = [];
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

function editPage(id: number, v: FormValues, saved = false, errors: Field[] = []): string {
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

const recordValues = (c: Customer): FormValues =>
  ({ name: c.name, email: c.email, phone: c.phone, credit_limit: String(c.credit_limit), active: c.active, notes: c.notes });

/** Decodes a query string or form body into a Map in which a repeated key keeps its last value. */
function lastValues(text: string): Map<string, string> {
  const m = new Map<string, string>();
  for (const [k, v] of new URLSearchParams(text)) m.set(k, v);
  return m;
}

/** The customer id in a path segment, if it is a decimal integer of an existing customer. */
function parseId(text: string): number | null {
  if (!/^[0-9]+$/.test(text)) return null;
  const id = Number(text);
  return customers.has(id) ? id : null;
}

function reply(res: ServerResponse, status: number, type: string | null, body: string,
  extra: OutgoingHttpHeaders = {}, onSent?: () => void): void {
  const headers: OutgoingHttpHeaders = { ...extra, "Content-Length": Buffer.byteLength(body) };
  if (type !== null) headers["Content-Type"] = type;
  res.writeHead(status, headers);
  res.end(body, onSent);
}
const html = (res: ServerResponse, status: number, body: string): void => reply(res, status, "text/html; charset=utf-8", body);
const notFound = (res: ServerResponse): void => reply(res, 404, "text/plain", "Not Found");

function handleGet(res: ServerResponse, path: string, query: string): void {
  if (path === "/") {
    const p = lastValues(query).get("page") ?? "1";
    if (/^[0-9]+$/.test(p) && Number(p) >= 1 && Number(p) <= pages) return html(res, 200, listPage(Number(p)));
    return notFound(res);
  }
  if (path === "/shutdown") {
    reply(res, 200, "text/plain", "bye", {}, () => {
      server.close();
      process.exit(0);
    });
    setTimeout(() => process.exit(0), 200); // see the header comment (Deno)
    return;
  }
  const segs = path.split("/");
  if (segs.length === 4 && segs[1] === "customers" && segs[3] === "edit") {
    const id = parseId(segs[2]);
    if (id !== null) {
      const saved = lastValues(query).get("saved") === "1";
      return html(res, 200, editPage(id, recordValues(customers.get(id)!), saved));
    }
  }
  notFound(res);
}

function handlePost(res: ServerResponse, path: string, body: Buffer): void {
  const segs = path.split("/");
  const id = segs.length === 3 && segs[1] === "customers" ? parseId(segs[2]) : null;
  if (id === null) return notFound(res);
  const form = lastValues(body.toString("latin1")); // the body is ASCII (percent-encoded)
  const v: FormValues = {
    name: form.get("name") ?? "",
    email: form.get("email") ?? "",
    phone: form.get("phone") ?? "",
    credit_limit: form.get("credit_limit") ?? "",
    active: form.has("active"),
    notes: form.get("notes") ?? "",
  };
  const errors = validate(v);
  if (errors.length > 0) return html(res, 422, editPage(id, v, false, errors));
  customers.set(id, { id, name: v.name, email: v.email, phone: v.phone, credit_limit: Number(v.credit_limit), active: v.active, notes: v.notes });
  reply(res, 303, null, "", { Location: `/customers/${id}/edit?saved=1` });
}

const server = createServer((req: IncomingMessage, res: ServerResponse): void => {
  const target = req.url ?? "/";
  const q = target.indexOf("?");
  const path = q < 0 ? target : target.slice(0, q);
  const query = q < 0 ? "" : target.slice(q + 1);
  const chunks: Buffer[] = [];
  req.on("data", (c: Buffer) => chunks.push(c));
  req.on("end", () => {
    if (req.method === "GET") handleGet(res, path, query);
    else if (req.method === "POST") handlePost(res, path, Buffer.concat(chunks));
    else notFound(res); // any other method, after its body was read
  });
});
server.listen(Number(process.argv[2]), "127.0.0.1");
