// Task: http - minimal HTTP server, written with the Express web framework.
// Third-party variant: Express 5.3.0 (npm, MIT, 65 packages with its dependencies).
//
// Approach: one Express app with three routes and a catch-all 404, listening on 127.0.0.1
// through app.listen (Express hands each request from node:http to its router). /json builds
// the response object and sends it with res.json, whose JSON.stringify output has no spaces,
// so it is the exact byte sequence of the spec. ETag generation and the X-Powered-By header are
// switched off: they are not part of the task. Express adds "; charset=utf-8" to the text
// responses' Content-Type, which the contract allows.
//
// TypeScript notes: Request, Response and NextFunction are imported from "express" with inline
// `type` modifiers, which Node's type stripping (and Deno and Bun) erase at load time, so the
// program needs no type package to run; @types/express would only be needed for deno check.
// Connection handling is Node's (one request per connection here, closed when the harness's
// Connection: close request is answered). On /shutdown the "bye" response is sent first
// ("finish" event), then the listener is closed and the process exits with code 0; there is a
// short fallback exit for Deno's node:http layer. The same file runs on Node.js, Deno and Bun.

import process from "node:process";
import express, { type Request, type Response } from "express";

interface Item { id: number; sq: number }

const app = express();
app.set("etag", false);
app.set("x-powered-by", false);

/** {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} as an object in that key order. */
function jsonBody(n: number): { n: number; sum: number; items: Item[] } {
  const items: Item[] = new Array(n);
  let sum = 0;
  for (let i = 0; i < n; i++) {
    items[i] = { id: i, sq: i * i };
    sum += i * i;
  }
  return { n, sum, items };
}

app.get("/", (_req: Request, res: Response): void => {
  res.type("text/plain").send("Hello, World!");
});

app.get("/json", (req: Request, res: Response): void => {
  res.json(jsonBody(Number(req.query.n ?? "0")));
});

app.get("/shutdown", (_req: Request, res: Response): void => {
  res.on("finish", () => {
    server.close();
    process.exit(0);
  });
  res.type("text/plain").send("bye");
  setTimeout(() => process.exit(0), 200); // Deno's node:http layer may not emit "finish"
});

app.use((_req: Request, res: Response): void => {
  res.status(404).type("text/plain").send("Not Found");
});

const server = app.listen(Number(process.argv[2]), "127.0.0.1");
