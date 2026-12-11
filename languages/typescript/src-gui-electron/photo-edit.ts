// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
// window; one pixel read back from the displayed image object; the result saved as PPM.
// Third-party variant: Electron 45.7.0 (npm, MIT; Chromium 156 + Node.js 24 in one runtime). This
// file is the Electron main process, run by the electron binary from the build folder.
//
// Image maths (exact integers on typed arrays, the standard-library source's code): brightness
// and contrast are one 256-entry lookup table; the blur is separable with exact intermediate sums
// (a horizontal pass into a Uint16Array, sums up to 4080, then a vertical pass, sums up to 65280,
// rounded only at the end: (sum + 128) >> 8), with clamped edge coordinates. Every step runs on
// the whole image, then the crop is copied out. All of it runs in the main process.
//
// GUI: the toolkit's image object is an HTML <canvas> in an inline page, sized w x h and shown at
// 1:1 in a BrowserWindow whose content size is w x h. The cropped RGB bytes go to the page as
// base64 text through webContents.executeJavaScript; the page decodes them
// (Uint8Array.fromBase64), expands them to RGBA in an ImageData and draws it with putImageData.
// The window is shown on "ready-to-show", two requestAnimationFrame callbacks confirm a frame
// after it became visible, and the centre pixel is read back from the canvas with getImageData
// (the canvas bitmap, not the screen: opaque sRGB pixels go in and come out unchanged).
//
// TypeScript notes: the electron package ships its own type definitions (electron.d.ts); Electron
// 45's Node.js 24 strips the types of the .ts entry at load time, so it runs without a build step.
// The scripts inside the page are plain JavaScript: Chromium runs them, not Node.js.
// the page keeps Electron's secure defaults (no Node.js integration). Output
// goes through writeSync(1) so it is complete before the screenshot hold. BENCH_HOLD_MS keeps the
// window up for screenshots (see the end).

import { readFileSync, writeFileSync, writeSync } from "node:fs";
import { Buffer } from "node:buffer";
import { resolve } from "node:path";
import process from "node:process";
import { app, BrowserWindow, Menu } from "electron";

/** The task's arguments: what follows this file on the command line (Chromium switches such as
 * Linux's --no-sandbox stay in process.argv, before the file). */
const taskArgs = (): string[] => process.argv.slice(process.argv.findIndex((a) => resolve(a) === import.meta.filename) + 1);

// ---- image maths --------------------------------------------------------------------------------
function readPpm(path: string): { w: number; h: number; px: Uint8Array } {
  const data = readFileSync(path);
  const fields: string[] = [];
  let pos = 0;
  const isSpace = (b: number): boolean => b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;
  while (fields.length < 4) { // magic, width, height, maxval
    while (isSpace(data[pos])) pos++;
    const start = pos;
    while (!isSpace(data[pos])) pos++;
    fields.push(data.toString("latin1", start, pos));
  }
  if (fields[0] !== "P6" || fields[3] !== "255") throw new Error("not a P6 PPM with maxval 255");
  const w = Number(fields[1]), h = Number(fields[2]);
  pos++; // exactly one whitespace byte
  return { w, h, px: new Uint8Array(data.buffer, data.byteOffset + pos, w * h * 3) };
}

/** Brightness +20 (clamped), then contrast x1.2 around 128, as one table. */
function toneCurve(): Uint8Array {
  const lut = new Uint8Array(256);
  for (let v = 0; v < 256; v++) {
    const b = Math.min(255, v + 20);
    const t = 6 * b - 128;
    lut[v] = t <= 0 ? 0 : Math.min(255, Math.floor(t / 5));
  }
  return lut;
}

/** 5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping, on interleaved RGB. */
function blur(w: number, h: number, src: Uint8Array): Uint8Array {
  const stride = w * 3;
  const hsum = new Uint16Array(w * h * 3);
  for (let y = 0; y < h; y++) {
    const row = y * stride;
    for (let x = 0; x < w; x++) {
      const x0 = row + Math.max(x - 2, 0) * 3, x1 = row + Math.max(x - 1, 0) * 3, x2 = row + x * 3;
      const x3 = row + Math.min(x + 1, w - 1) * 3, x4 = row + Math.min(x + 2, w - 1) * 3;
      for (let c = 0; c < 3; c++) {
        hsum[x2 + c] = src[x0 + c] + 4 * (src[x1 + c] + src[x3 + c]) + 6 * src[x2 + c] + src[x4 + c];
      }
    }
  }
  const out = new Uint8Array(w * h * 3);
  for (let y = 0; y < h; y++) {
    const r0 = Math.max(y - 2, 0) * stride, r1 = Math.max(y - 1, 0) * stride, r2 = y * stride;
    const r3 = Math.min(y + 1, h - 1) * stride, r4 = Math.min(y + 2, h - 1) * stride;
    for (let i = 0; i < stride; i++) {
      out[r2 + i] = (hsum[r0 + i] + 4 * (hsum[r1 + i] + hsum[r3 + i]) + 6 * hsum[r2 + i] + hsum[r4 + i] + 128) >> 8;
    }
  }
  return out;
}

// ---- the window ----------------------------------------------------------------------------------
const page = (w: number, h: number): string => `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Photo</title></head>
<body style="margin: 0; overflow: hidden">
<canvas id="photo" width="${w}" height="${h}" style="display: block; width: ${w}px; height: ${h}px"></canvas>
<script>
function show(base64) {
  const canvas = document.getElementById("photo");
  const rgb = Uint8Array.fromBase64(base64);
  const image = new ImageData(canvas.width, canvas.height);
  const rgba = image.data;
  for (let i = 0, j = 0; i < rgb.length; i += 3, j += 4) {
    rgba[j] = rgb[i];
    rgba[j + 1] = rgb[i + 1];
    rgba[j + 2] = rgb[i + 2];
    rgba[j + 3] = 255;
  }
  canvas.getContext("2d").putImageData(image, 0, 0);
}
function pixel(x, y) {
  return [...document.getElementById("photo").getContext("2d").getImageData(x, y, 1, 1).data.subarray(0, 3)];
}
</script>
</body></html>`;

// ---- the program -------------------------------------------------------------------------------
async function main(): Promise<void> {
  const [src, dst, cxText, cyText, cwText, chText] = taskArgs();
  const [cx, cy, cw, ch] = [cxText, cyText, cwText, chText].map(Number);
  const { w, h, px } = readPpm(src);

  const lut = toneCurve();
  const toned = new Uint8Array(px.length);
  for (let i = 0; i < px.length; i++) toned[i] = lut[px[i]]; // steps 2 and 3 on the whole image
  const blurred = blur(w, h, toned); // step 4 on the whole image
  const cropped = new Uint8Array(cw * ch * 3); // step 5
  for (let y = 0; y < ch; y++) cropped.set(blurred.subarray(((cy + y) * w + cx) * 3, ((cy + y) * w + cx + cw) * 3), y * cw * 3);

  // Windows: keep painting while the window is covered; Chromium's occlusion tracking would drop
  // the frame of a hidden window (and so blank a PrintWindow capture).
  app.commandLine.appendSwitch("disable-features", "CalculateNativeWinOcclusion");
  Menu.setApplicationMenu(null);
  await app.whenReady();
  const win = new BrowserWindow({ width: cw, height: ch, useContentSize: true, title: "Photo", show: false });
  const rendered = new Promise<void>((done) => win.once("ready-to-show", () => done()));
  await win.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(page(cw, ch))}`);
  const view = win.webContents;
  await view.executeJavaScript(`show("${Buffer.from(cropped.buffer, cropped.byteOffset, cropped.length).toString("base64")}")`);
  await rendered;
  win.show();
  await view.executeJavaScript("new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => done())))");
  const center: number[] = await view.executeJavaScript(`pixel(${cw >> 1}, ${ch >> 1})`);

  const header = new TextEncoder().encode(`P6\n${cw} ${ch}\n255\n`);
  const ppm = new Uint8Array(header.length + cropped.length);
  ppm.set(header);
  ppm.set(cropped, header.length);
  writeFileSync(dst, ppm);
  const sums = [0, 0, 0];
  for (let i = 0; i < cropped.length; i += 3) {
    sums[0] += cropped[i];
    sums[1] += cropped[i + 1];
    sums[2] += cropped[i + 2];
  }
  writeSync(1, `window=${win.getTitle()}\nwidth=${cw}\nheight=${ch}\nsum_r=${sums[0]}\nsum_g=${sums[1]}\nsum_b=${sums[2]}\n` +
    `center=${cw >> 1},${ch >> 1}:${center.join(",")}\n`);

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
