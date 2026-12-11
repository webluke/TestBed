# Task 8: `http` (network server)

**Arguments:** `port`

Start an HTTP server listening on `127.0.0.1:<port>` and serve requests until asked to shut
down. Use the highest-level HTTP facility in the standard library (e.g. Go `net/http`, Java
`com.sun.net.httpserver`, Python `http.server`), or raw TCP sockets if the standard library has
no HTTP server. Threads or async I/O are allowed but not required.

Routes (method is always `GET`; ignore request headers and any request body):

| Path | Status | `Content-Type` | Body |
|------|--------|----------------|------|
| `/` | 200 | `text/plain` | `Hello, World!` |
| `/json?n=K` | 200 | `application/json` | see below (`0 <= K <= 1000`) |
| `/shutdown` | 200 | `text/plain` | `bye`, then the process exits with code 0 |
| anything else | 404 | `text/plain` | `Not Found` |

`/json?n=K` returns this exact byte sequence (no spaces, no newline):

```
{"n":K,"sum":S,"items":[{"id":0,"sq":0},{"id":1,"sq":1},...,{"id":K-1,"sq":(K-1)^2}]}
```

where `S = sum of i*i for i in 0..K-1`. For `K = 0` the items array is `[]`.

Every response must have a correct `Content-Length` header. The server may close the connection
after each response or honour keep-alive; the harness sends `Connection: close` and reads until
end-of-stream.

The harness:

1. waits until the port accepts connections (reported as **time-to-ready**),
2. checks `/`, `/json?n=0`, `/json?n=10` and a 404 for exact bodies,
3. sends `requests` GETs that alternate between `/` and `/json?n=100` from `concurrency` client
   threads, recording latency percentiles, requests/second and bytes on the wire,
4. calls `/shutdown` and waits for the process to exit, then records CPU time and peak memory.
