// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back, close.
// Third-party variant: Electron 45.7.0 (npm, MIT; Chromium 156 + Node.js 24 in one runtime). This
// file is the Electron main process, run by the electron binary from the build folder.
//
// Approach: Electron's toolkit is a Chromium page in a BrowserWindow. The page is an inline HTML
// document (a data: URL) with a <p> label and a <button>. The window is created hidden, loaded,
// and shown once Electron reports "ready-to-show" (the page has rendered its first frame); two
// requestAnimationFrame callbacks in the page then confirm that a frame was produced after the
// window became visible. The texts are read back from the DOM elements with
// webContents.executeJavaScript, and the title from the native window (getTitle). The page runs
// with Electron's default secure settings (no Node.js integration, context isolation on).
//
// TypeScript notes: the electron package ships its own type definitions (electron.d.ts); Electron
// 45's Node.js 24 strips the types of the .ts entry at load time, so it runs without a build step.
// The scripts inside the page are plain JavaScript: Chromium runs them, not Node.js. The main
// process is an ES module (Electron 28+); app.whenReady() is awaited in main(), not at the top
// level (that deadlocks Electron's ESM loader). The default application menu is removed
// (Menu.setApplicationMenu(null)): the task has no menu. Output goes through writeSync(1) so it is
// complete before the screenshot hold. BENCH_HOLD_MS keeps the window up for screenshots (see the
// end).

import { writeSync } from "node:fs";
import process from "node:process";
import { app, BrowserWindow, Menu } from "electron";

const PAGE = `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Bench</title></head>
<body style="font: 16px system-ui, sans-serif; margin: 24px">
<p id="label">Hello, World!</p>
<button id="quit" onclick="window.close()">Quit</button>
</body></html>`;

async function main(): Promise<void> {
  // Windows: keep painting while the window is covered; Chromium's occlusion tracking would drop
  // the frame of a hidden window (and so blank a PrintWindow capture).
  app.commandLine.appendSwitch("disable-features", "CalculateNativeWinOcclusion");
  Menu.setApplicationMenu(null);
  await app.whenReady();
  const win = new BrowserWindow({ width: 480, height: 320, useContentSize: true, title: "Bench", show: false });
  const rendered = new Promise<void>((done) => win.once("ready-to-show", () => done()));
  await win.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(PAGE)}`);
  await rendered;
  win.show();
  const page = win.webContents;
  await page.executeJavaScript("new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => done())))");

  const [label, button]: [string, string] = await page.executeJavaScript(
    '[document.getElementById("label").textContent, document.getElementById("quit").textContent]');
  writeSync(1, `window=${win.getTitle()}\nlabel=${label}\nbutton=${button}\n`);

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
