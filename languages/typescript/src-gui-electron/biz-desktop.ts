// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
// Third-party variant: Electron 45.7.0 (npm, MIT; Chromium 156 + Node.js 24 in one runtime). This
// file is the Electron main process, run by the electron binary from the build folder.
//
// GUI: an inline HTML page in an 800x600 BrowserWindow titled "Customers": an HTML list box
// (<select size>, Chromium's standard list widget) with one Option per customer, and a form with
// the id label (<span>), <input type="text"> fields for name, email, phone and credit limit, a
// check box, a <textarea> for the notes and a Save button. The main process drives the page with
// small functions defined in it, called through webContents.executeJavaScript with JSON
// arguments: values go in with .value / .checked and come back the same way (a textarea keeps
// "\n" line breaks as they are). The window is shown on "ready-to-show", then two
// requestAnimationFrame callbacks confirm a frame after it became visible. The save step is what
// the Save button would run, called directly from the main process (as a UI test driver would).
// The page keeps Electron's secure defaults (no Node.js integration).
//
// HTTP: customer A uses fetch (Node.js's built-in HTTP client API, in Electron's main process) for
// GET /customers and the PUT; customer B is loaded and saved with hand-written HTTP/1.1 requests
// over node:net TCP sockets. JSON: JSON.parse / JSON.stringify; the PUT body is an object literal
// whose keys are in contract order, sent as UTF-8 bytes (so fetch sends a Content-Length). The
// data, validation and HTTP code is the standard-library source's.
//
// TypeScript notes: the electron package ships its own type definitions (electron.d.ts); Electron
// 45's Node.js 24 strips the types of the .ts entry at load time, so it runs without a build step.
// The scripts inside the page are plain JavaScript: Chromium runs them, not Node.js.
// BENCH_HOLD_MS keeps the window up for screenshots (see the end).

import { Buffer } from "node:buffer";
import { readFileSync, writeSync } from "node:fs";
import { connect } from "node:net";
import { resolve } from "node:path";
import process from "node:process";
import { app, BrowserWindow, Menu } from "electron";

/** The task's arguments: what follows this file on the command line (Chromium switches such as
 * Linux's --no-sandbox stay in process.argv, before the file). */
const taskArgs = (): string[] => process.argv.slice(process.argv.findIndex((a) => resolve(a) === import.meta.filename) + 1);

// ---- data, validation, HTTP ---------------------------------------------------------------------
interface Customer {
  id: number;
  name: string;
  email: string;
  phone: string;
  credit_limit: number;
  active: boolean;
  notes: string;
}
/** The six editable values as the widgets hold them. */
interface FormValues {
  name: string;
  email: string;
  phone: string;
  credit_limit: string;
  active: boolean;
  notes: string;
}
type Field = keyof FormValues;
type TextField = Exclude<Field, "active">;
interface Edits {
  a: { id: number; invalid: Partial<FormValues>; valid: FormValues };
  b: { id: number; valid: FormValues };
}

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
function validate(v: FormValues): string[] {
  const errors: string[] = [];
  const len = codePoints(v.name);
  if (len < 1 || len > 100) errors.push("name");
  const at = v.email.indexOf("@");
  const domain = v.email.slice(at + 1);
  if (at < 1 || v.email.indexOf("@", at + 1) >= 0 || !domain.slice(1, -1).includes(".")) errors.push("email");
  if (!/^[0-9]{1,7}$/.test(v.credit_limit) || Number(v.credit_limit) > 1000000) errors.push("credit_limit");
  return errors;
}

/** The PUT body: the seven fields in contract order, credit_limit as a JSON integer. */
function putBody(id: number, v: FormValues): Uint8Array<ArrayBuffer> {
  const record: Customer = {
    id, name: v.name, email: v.email, phone: v.phone, credit_limit: Number(v.credit_limit), active: v.active, notes: v.notes,
  };
  return new TextEncoder().encode(JSON.stringify(record));
}

/** One hand-written HTTP/1.1 exchange on a new TCP connection. */
function rawRequest(port: number, method: string, path: string, body: Uint8Array | null = null): Promise<{ status: number; body: string }> {
  return new Promise((resolve, reject) => {
    const head = `${method} ${path} HTTP/1.1\r\nHost: 127.0.0.1:${port}\r\n` +
      (body === null ? "" : `Content-Type: application/json\r\nContent-Length: ${body.length}\r\n`) +
      "Connection: close\r\n\r\n";
    const chunks: Buffer[] = [];
    const sock = connect(port, "127.0.0.1", () => {
      sock.write(head);
      if (body !== null) sock.write(body);
    });
    sock.on("data", (c: Buffer) => chunks.push(c));
    sock.on("error", reject);
    sock.on("end", () => {
      const data = Buffer.concat(chunks);
      const end = data.indexOf("\r\n\r\n");
      if (end < 0) return reject(new Error(`${method} ${path}: no response header`));
      const lines = data.toString("latin1", 0, end).split("\r\n");
      const status = Number(lines[0].split(" ")[1]);
      let length = data.length - end - 4; // until the server closes, unless Content-Length says
      for (const line of lines.slice(1)) {
        const colon = line.indexOf(":");
        if (line.slice(0, colon).trim().toLowerCase() === "content-length") length = Number(line.slice(colon + 1).trim());
      }
      resolve({ status, body: data.subarray(end + 4, end + 4 + length).toString("utf8") });
    });
  });
}

const esc = (s: string): string => s.replaceAll("\\", "\\\\").replaceAll("\n", "\\n").replaceAll("\t", "\\t");

// ---- the window ----------------------------------------------------------------------------------
const PAGE = `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head>
<body style="margin: 0; padding: 8px; box-sizing: border-box; height: 100vh; display: flex; gap: 12px; font: 13px system-ui, sans-serif">
<select id="list" size="2" style="width: 320px; height: 100%"></select>
<form onsubmit="return false" style="flex: 1; display: grid; grid-template-columns: auto 1fr; gap: 6px 8px; align-content: start">
<span>Id</span><span id="id"></span>
<label for="name">Name</label><input type="text" id="name">
<label for="email">Email</label><input type="text" id="email">
<label for="phone">Phone</label><input type="text" id="phone">
<label for="credit_limit">Credit limit</label><input type="text" id="credit_limit">
<label for="active">Active</label><input type="checkbox" id="active" style="justify-self: start">
<label for="notes">Notes</label><textarea id="notes" rows="10"></textarea>
<span></span><button id="save" type="button" style="justify-self: start">Save</button>
</form>
<script>
const $ = (id) => document.getElementById(id);
function fillList(items) {
  const options = document.createDocumentFragment();
  for (const text of items) options.append(new Option(text));
  $("list").append(options);
}
function select(i) {
  $("list").selectedIndex = i;
  $("list").options[i].scrollIntoView({ block: "nearest" });
}
function setId(text) { $("id").textContent = text; }
function getId() { return $("id").textContent; }
function set(values) {
  for (const [field, value] of Object.entries(values)) {
    if (field === "active") $(field).checked = value;
    else $(field).value = value;
  }
}
function form() {
  return { name: $("name").value, email: $("email").value, phone: $("phone").value,
    credit_limit: $("credit_limit").value, active: $("active").checked, notes: $("notes").value };
}
function setItemText(i, text) { $("list").options[i].text = text; }
function itemText(i) { return $("list").options[i].text; }
function count() { return $("list").options.length; }
</script>
</body></html>`;

// ---- the program --------------------------------------------------------------------------------
async function main(): Promise<void> {
  const FIELDS: Field[] = ["name", "email", "phone", "credit_limit", "active", "notes"];
  const [portText, editsPath] = taskArgs();
  const port = Number(portText);
  const edits: Edits = JSON.parse(readFileSync(editsPath, "utf8"));
  const base = `http://127.0.0.1:${port}`;

  // 1. Load with the HTTP client API.
  const listResponse = await fetch(`${base}/customers`);
  if (listResponse.status !== 200) throw new Error(`GET /customers: status ${listResponse.status}`);
  const customers = ((await listResponse.json()) as { customers: Customer[] }).customers;

  // 2. The window.
  // Windows: keep painting while the window is covered; Chromium's occlusion tracking would drop
  // the frame of a hidden window (and so blank a PrintWindow capture).
  app.commandLine.appendSwitch("disable-features", "CalculateNativeWinOcclusion");
  Menu.setApplicationMenu(null);
  await app.whenReady();
  const win = new BrowserWindow({ width: 800, height: 600, useContentSize: true, title: "Customers", show: false });
  const rendered = new Promise<void>((done) => win.once("ready-to-show", () => done()));
  await win.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(PAGE)}`);
  /** Calls a function of the page with JSON arguments; resolves to its result. */
  const ui = (fn: string, ...args: unknown[]): Promise<any> => win.webContents.executeJavaScript(`${fn}(${args.map((x) => JSON.stringify(x)).join(",")})`);
  await ui("fillList", customers.map((c) => `${c.id} ${c.name}`));
  await rendered;
  win.show();
  await win.webContents.executeJavaScript("new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => done())))");

  const fill = async (c: Customer): Promise<void> => {
    await ui("setId", String(c.id));
    await ui("set", Object.fromEntries(FIELDS.map((f) => [f, f === "credit_limit" ? String(c.credit_limit) : c[f]])));
  };

  // 3. Customer A over the HTTP client API.
  const a = edits.a.id;
  await ui("select", a - 1);
  await fill(customers[a - 1]);
  await ui("set", edits.a.invalid);
  const aErrors = validate(await ui("form"));
  if (aErrors.length === 0) throw new Error("customer A: the invalid edit passed validation");
  await ui("set", edits.a.valid);
  const va: FormValues = await ui("form");
  if (validate(va).length > 0) throw new Error(`customer A: valid edit rejected: ${validate(va)}`);
  const putA = await fetch(`${base}/customers/${a}`, { method: "PUT", headers: { "Content-Type": "application/json" }, body: putBody(a, va) });
  await putA.arrayBuffer();
  await ui("setItemText", a - 1, `${a} ${va.name}`);

  // 4. Customer B over hand-written HTTP/1.1 on raw sockets.
  const b = edits.b.id;
  await ui("select", b - 1);
  const got = await rawRequest(port, "GET", `/customers/${b}`);
  if (got.status !== 200) throw new Error(`GET /customers/${b}: status ${got.status}`);
  await fill(JSON.parse(got.body));
  await ui("set", edits.b.valid);
  const vb: FormValues = await ui("form");
  if (validate(vb).length > 0) throw new Error(`customer B: valid edit rejected: ${validate(vb)}`);
  const putB = await rawRequest(port, "PUT", `/customers/${b}`, putBody(b, vb));
  await ui("setItemText", b - 1, `${b} ${vb.name}`);

  // 5. Read everything back from the widgets (a synchronous write: complete before the hold).
  const form: FormValues = await ui("form");
  const out = [
    `window=${win.getTitle()}`,
    `customers=${await ui("count")}`,
    `a.id=${a}`,
    `a.errors=${aErrors.join(",")}`,
    `a.status=${putA.status}`,
    `b.id=${b}`,
    `b.status=${putB.status}`,
    `list.a=${await ui("itemText", a - 1)}`,
    `list.b=${await ui("itemText", b - 1)}`,
    `form.id=${await ui("getId")}`,
    ...FIELDS.map((f) => `form.${f}=${form[f]}`),
  ];
  writeSync(1, out.map((line) => `${esc(line)}\n`).join(""));

  // Screenshots only: with BENCH_HOLD_MS set, keep the window up (event loop running) after printing.
  const holdMs = Number(process.env.BENCH_HOLD_MS || 0);
  if (holdMs > 0) await new Promise<void>((done) => setTimeout(done, holdMs));
  win.destroy();
  app.exit(0);
}

main().catch((e: unknown) => {
  process.stderr.write(`${e instanceof Error ? e.stack : e}\n`);
  app.exit(1);
});
