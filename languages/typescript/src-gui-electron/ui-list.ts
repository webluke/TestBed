// Task: ui-list - fill the toolkit's standard list control with every line of a file, select and
// scroll to the middle item, wait for the paint, read the control back.
// Third-party variant: Electron 45.7.0 (npm, MIT; Chromium 156 + Node.js 24 in one runtime). This
// file is the Electron main process, run by the electron binary from the build folder.
//
// Approach: the list control is an HTML list box (<select size>, Chromium's standard list
// widget) filling an inline page in a BrowserWindow. The main process reads the file (as the
// standard-library source) and hands the lines to the page as a JSON array through
// webContents.executeJavaScript, where they are appended in one go: an Option element per line
// into a DocumentFragment, then the fragment into the <select> (the DOM's bulk insert). The middle
// item is selected with selectedIndex and scrolled into view with scrollIntoView. The window is
// shown on "ready-to-show", and two requestAnimationFrame callbacks confirm a frame after it
// became visible. Count, first, last and selected item texts are read back from the <select>.
//
// TypeScript notes: the electron package ships its own type definitions (electron.d.ts); Electron
// 45's Node.js 24 strips the types of the .ts entry at load time, so it runs without a build step.
// The scripts inside the page are plain JavaScript: Chromium runs them, not Node.js.
// the page keeps Electron's secure defaults (no Node.js integration); JSON
// strings are valid JavaScript literals, so the array goes into the page as script text. Output
// goes through writeSync(1) so it is complete before the screenshot hold. BENCH_HOLD_MS keeps the
// window up for screenshots (see the end).

import { readFileSync, writeSync } from "node:fs";
import { resolve } from "node:path";
import process from "node:process";
import { app, BrowserWindow, Menu } from "electron";

/** The task's arguments: what follows this file on the command line (Chromium switches such as
 * Linux's --no-sandbox stay in process.argv, before the file). */
const taskArgs = (): string[] => process.argv.slice(process.argv.findIndex((a) => resolve(a) === import.meta.filename) + 1);

/** What the page reports back from the list box. */
interface ReadBack { count: number; first: string; last: string; selected: string }

const PAGE = `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Bench List</title></head>
<body style="margin: 0">
<select id="list" size="2" style="position: fixed; inset: 0; width: 100%; height: 100%; border: 0; font: 14px system-ui, sans-serif"></select>
<script>
function fill(lines) {
  const list = document.getElementById("list");
  const items = document.createDocumentFragment();
  for (const text of lines) items.append(new Option(text));
  list.append(items);
  const mid = lines.length >> 1;
  list.selectedIndex = mid;
  list.options[mid].scrollIntoView({ block: "center" });
}
function readBack() {
  const list = document.getElementById("list");
  const n = list.options.length;
  return { count: n, first: list.options[0].text, last: list.options[n - 1].text, selected: list.options[list.selectedIndex].text };
}
</script>
</body></html>`;

async function main(): Promise<void> {
  const lines = readFileSync(taskArgs()[0], "latin1").split("\n").map((s) => (s.endsWith("\r") ? s.slice(0, -1) : s));
  if (lines.at(-1) === "") lines.pop();

  // Windows: keep painting while the window is covered; Chromium's occlusion tracking would drop
  // the frame of a hidden window (and so blank a PrintWindow capture).
  app.commandLine.appendSwitch("disable-features", "CalculateNativeWinOcclusion");
  Menu.setApplicationMenu(null);
  await app.whenReady();
  const win = new BrowserWindow({ width: 480, height: 640, useContentSize: true, title: "Bench List", show: false });
  const rendered = new Promise<void>((done) => win.once("ready-to-show", () => done()));
  await win.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(PAGE)}`);
  const page = win.webContents;
  await page.executeJavaScript(`fill(${JSON.stringify(lines)})`);
  await rendered;
  win.show();
  await page.executeJavaScript("new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => done())))");

  const r: ReadBack = await page.executeJavaScript("readBack()");
  writeSync(1, `items=${r.count}\nfirst=${r.first}\nlast=${r.last}\nselected=${r.selected}\n`);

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
