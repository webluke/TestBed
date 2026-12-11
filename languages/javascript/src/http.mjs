// Task: http - minimal HTTP server using the standard library's node:http module.
//
// Approach: http.createServer with one request handler, bound to 127.0.0.1. Node serves all
// connections concurrently on a single thread through its event loop (libuv), so no threads
// are needed. The request target is parsed with the WHATWG URL class.
//
// JavaScript notes: bodies are built as strings and sent with an explicit Content-Length
// (Buffer.byteLength - all bodies are ASCII, so it equals the string length). On /shutdown the
// "bye" response is flushed first (res.end callback), then the listener is closed and the
// process exits with code 0. The same file runs unchanged on Deno and Bun, which implement
// node:http.

import { Buffer } from "node:buffer";
import { createServer } from "node:http";
import process from "node:process";

/** Builds {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} without spaces. */
function jsonBody(n) {
  const items = new Array(n);
  let sum = 0;
  for (let i = 0; i < n; i++) {
    items[i] = `{"id":${i},"sq":${i * i}}`;
    sum += i * i;
  }
  return `{"n":${n},"sum":${sum},"items":[${items.join(",")}]}`;
}

function send(res, status, contentType, body, onSent) {
  res.writeHead(status, {
    "Content-Type": contentType,
    "Content-Length": Buffer.byteLength(body),
  });
  res.end(body, onSent);
}

const server = createServer((req, res) => {
  const url = new URL(req.url ?? "/", "http://127.0.0.1");
  switch (url.pathname) {
    case "/":
      send(res, 200, "text/plain", "Hello, World!");
      break;
    case "/json":
      send(res, 200, "application/json", jsonBody(Number(url.searchParams.get("n") ?? "0")));
      break;
    case "/shutdown":
      send(res, 200, "text/plain", "bye", () => {
        server.close();
        process.exit(0);
      });
      // Deno's node:http layer does not always run the end() callback, so exit shortly
      // afterwards regardless (the response has been handed to the socket by then).
      setTimeout(() => process.exit(0), 200);
      break;
    default:
      send(res, 404, "text/plain", "Not Found");
  }
});

server.listen(Number(process.argv[2]), "127.0.0.1");
