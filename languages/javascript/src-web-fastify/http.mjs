// Task: http - minimal HTTP server, written with the Fastify web framework.
// Third-party variant: Fastify 5.12 (npm, MIT, OpenJS Foundation).
//
// Approach: one Fastify instance with three routes and a not-found handler, listening on
// 127.0.0.1. Fastify's router (find-my-way) matches paths exactly: case-sensitive, no
// trailing-slash or duplicate-slash folding (its defaults). Automatic HEAD routes are off, so a
// HEAD request is 404 like every other method the contract does not list; a wrong method on a
// known path goes to the not-found handler too. /json sends an object, which Fastify serializes
// with JSON.stringify (no spaces: the exact bytes of the spec) and sends with Content-Length.
// Fastify's logger is off by default. Text responses get "; charset=utf-8", which the contract
// allows.
//
// JavaScript notes: on /shutdown the "bye" response is sent first ("finish" on the raw Node
// response), then the process exits with code 0; there is a short fallback exit for Deno's
// node:http layer. The same file runs on Node.js, Deno and Bun.

import process from "node:process";
import Fastify from "fastify";

const app = Fastify({ exposeHeadRoutes: false });

/** {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} as an object in that key order. */
function jsonBody(n) {
  const items = new Array(n);
  let sum = 0;
  for (let i = 0; i < n; i++) {
    items[i] = { id: i, sq: i * i };
    sum += i * i;
  }
  return { n, sum, items };
}

app.get("/", async (_req, reply) => reply.type("text/plain").send("Hello, World!"));

app.get("/json", async (req, reply) => reply.send(jsonBody(Number(req.query.n ?? "0"))));

app.get("/shutdown", async (_req, reply) => {
  reply.raw.on("finish", () => process.exit(0));
  setTimeout(() => process.exit(0), 200); // Deno's node:http layer may not emit "finish"
  return reply.type("text/plain").send("bye");
});

app.setNotFoundHandler(async (_req, reply) => reply.code(404).type("text/plain").send("Not Found"));

await app.listen({ port: Number(process.argv[2]), host: "127.0.0.1" });
