// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// urlencoded posts, 303 after a save, 422 with errors), written with the Fastify web framework.
// Third-party variant: Fastify 5.12 + @fastify/formbody 9.0 (npm, MIT, OpenJS Foundation).
//
// Approach: a Fastify instance whose router (find-my-way) matches paths exactly (case-sensitive,
// no trailing-slash or duplicate-slash folding: its defaults), with route parameters for the
// customer id, which the handlers check to be decimal digits (anything else is the 404).
// Automatic HEAD routes are off and a wrong method on a known path goes to the not-found
// handler, so every method other than GET and POST is 404. Query strings come from req.query and
// form posts are decoded by @fastify/formbody (fast-querystring): pairs on "&", key/value on the
// first "=", "+" as a space, %XX bytes as UTF-8. A repeated key arrives as an array, and its last
// element is used. Templates are template literals with a small HTML escaper (& < > " '), shared
// with the standard-library source.
//
// Runtime notes: one event-loop thread runs each handler to completion, so state cannot be
// corrupted by concurrent requests. Names are validated in code points (a surrogate pair counts
// once). reply.send sets Content-Length in bytes. On /shutdown the response is sent ("finish"),
// then the process exits; there is a short fallback exit for Deno's node:http layer.
// TypeScript notes: FastifyRequest and FastifyReply are imported from "fastify" with inline `type`
// modifiers, which Node's type stripping (and Deno and Bun) erase at load time; Fastify ships its
// own type declarations, so no @types package is needed.

import { readFileSync } from "node:fs";
import process from "node:process";
import Fastify, { type FastifyReply, type FastifyRequest } from "fastify";
import formbody from "@fastify/formbody";

type Fields = Record<string, string | string[] | undefined>;
type Req = FastifyRequest<{ Params: { id?: string }; Querystring: Fields; Body: Fields | undefined }>;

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

/** The last value of a query or form key (a repeated key is an array); undefined if absent. */
function last(v: unknown): string | undefined {
  const x = Array.isArray(v) ? v[v.length - 1] : v;
  return typeof x === "string" ? x : undefined;
}

/** The customer id in a path segment, if it is a decimal integer of an existing customer. */
function parseId(text: string): number | null {
  if (!/^[0-9]+$/.test(text)) return null;
  const id = Number(text);
  return customers.has(id) ? id : null;
}

const html = (reply: FastifyReply, status: number, body: string): FastifyReply => reply.code(status).type("text/html; charset=utf-8").send(body);
const notFound = (reply: FastifyReply): FastifyReply => reply.code(404).type("text/plain").send("Not Found");

const app = Fastify({ exposeHeadRoutes: false });
await app.register(formbody);

app.get("/", async (req: Req, reply: FastifyReply) => {
  const p = last(req.query.page) ?? "1";
  if (typeof p === "string" && /^[0-9]+$/.test(p) && Number(p) >= 1 && Number(p) <= pages) return html(reply, 200, listPage(Number(p)));
  return notFound(reply);
});

app.get("/customers/:id/edit", async (req: Req, reply: FastifyReply) => {
  const id = parseId(req.params.id ?? "");
  if (id === null) return notFound(reply);
  return html(reply, 200, editPage(id, recordValues(customers.get(id)!), last(req.query.saved) === "1"));
});

app.post("/customers/:id", async (req: Req, reply: FastifyReply) => {
  const id = parseId(req.params.id ?? "");
  if (id === null) return notFound(reply);
  const form = req.body ?? {};
  const field = (k: string): string => last(form[k]) ?? "";
  const v: FormValues = { name: field("name"), email: field("email"), phone: field("phone"),
    credit_limit: field("credit_limit"), active: form.active !== undefined, notes: field("notes") };
  const errors = validate(v);
  if (errors.length > 0) return html(reply, 422, editPage(id, v, false, errors));
  customers.set(id, { id, name: v.name, email: v.email, phone: v.phone, credit_limit: Number(v.credit_limit), active: v.active, notes: v.notes });
  return reply.code(303).header("location", `/customers/${id}/edit?saved=1`).send("");
});

app.get("/shutdown", async (_req: FastifyRequest, reply: FastifyReply) => {
  reply.raw.on("finish", () => process.exit(0));
  setTimeout(() => process.exit(0), 200); // see the header comment (Deno)
  return reply.type("text/plain").send("bye");
});

// Unknown paths, other methods, a POST to an unknown path: 404 (Fastify has read the body).
app.setNotFoundHandler(async (_req: FastifyRequest, reply: FastifyReply) => notFound(reply));

await app.listen({ port: Number(process.argv[2]), host: "127.0.0.1" });
