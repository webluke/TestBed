// Task: http - minimal HTTP server using the standard library's node:http module.
//
// Approach: http.createServer with one request handler, bound to 127.0.0.1. All connections
// are served concurrently on one thread through the event loop, so no threads are needed.
// The request target is parsed with the WHATWG URL class.
//
// TypeScript notes: request/response types come from node:http via `import type`-style
// inline modifiers, which are erased at load time (required by Node's type stripping). Bodies
// are ASCII strings sent with an explicit Content-Length. On /shutdown the "bye" response is
// flushed first (res.end callback), then the listener is closed and the process exits with 0.

import { Buffer } from "node:buffer";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import process from "node:process";

type ContentType = "text/plain" | "application/json";

/** Builds {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} without spaces. */
function jsonBody(n: number): string {
  const items: string[] = new Array<string>(n);
  let sum = 0;
  for (let i = 0; i < n; i++) {
    items[i] = `{"id":${i},"sq":${i * i}}`;
    sum += i * i;
  }
  return `{"n":${n},"sum":${sum},"items":[${items.join(",")}]}`;
}

function send(
  res: ServerResponse,
  status: number,
  contentType: ContentType,
  body: string,
  onSent?: () => void,
): void {
  res.writeHead(status, {
    "Content-Type": contentType,
    "Content-Length": Buffer.byteLength(body),
  });
  res.end(body, onSent);
}

const server = createServer((req: IncomingMessage, res: ServerResponse): void => {
  const url = new URL(req.url ?? "/", "http://127.0.0.1");
  switch (url.pathname) {
    case "/":
      send(res, 200, "text/plain", "Hello, World!");
      break;
    case "/json":
      send(res, 200, "application/json", jsonBody(Number(url.searchParams.get("n") ?? "0")));
      break;
    case "/shutdown":
      send(res, 200, "text/plain", "bye", (): void => {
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
