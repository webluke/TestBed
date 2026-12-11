# Task 22: `chat-server` (many concurrent TCP connections)

> **Contract version 1 (2026-12-10).** Changes to the wire contract are listed here.
> - v1: first version.

**Arguments:** `port`.

A chat server with rooms over a plain line protocol: hundreds of clients connected at once, every
message fanned out to everyone in the room. It measures how a language handles many sockets
(threads, async I/O, `select`/`poll`/`epoll`, green threads: all allowed), message throughput and
delivery latency.

Listen on `127.0.0.1:<port>` with TCP, using the standard library's sockets (or its
networking framework). Use a listen backlog of at least 128.

## Protocol

UTF-8 text lines. The server accepts lines ending in `\n` or `\r\n` (strip one trailing `\r`) and
ends every line it sends with `\n`. Lines are at most 4096 bytes. A connection can send its lines in
any TCP segmentation (several lines in one segment, one line split across segments); the server
must buffer accordingly.

| Client sends | Server does |
|---|---|
| `JOIN <room> <name>` | joins the room; replies `OK` to this client. `room` and `name` are 1–32 characters of `A-Z a-z 0-9 _ -`. |
| `MSG <text>` | sends `<room> <name>: <text>` to **every** client in the sender's room, **including the sender**. `text` is everything after `MSG ` (any UTF-8 except line breaks, possibly empty). |
| `QUIT` | replies `BYE`, then closes the connection and removes the client from its room. |
| `SHUTDOWN` | replies `BYE` to this client, closes every connection, exits with status 0. Allowed as the first line of a connection. |
| anything else, a second `JOIN`, `MSG` before `JOIN`, a malformed `JOIN` | replies `ERR` to this client; the connection stays open. |

A client that disconnects without `QUIT` is removed from its room. Writes to a client that has
gone away are ignored (they must not stop the server).

**Delivery guarantees** (the driver checks them):

* A client receives a room message only if it received `OK` for that room before the server
  processed the `MSG`; it then receives it **exactly once**.
* All messages from one sender reach every receiver **in the order they were sent**. Messages
  from different senders may interleave in any order.
* Nothing is dropped, even when a receiver reads slowly: buffer, or block the sender, but don't
  discard.

Example (two clients in room `r1`):

```
alice → JOIN r1 alice          alice ← OK
bob   → JOIN r1 bob            bob   ← OK
alice → MSG hi 😀              alice ← r1 alice: hi 😀
                               bob   ← r1 alice: hi 😀
bob   → QUIT                   bob   ← BYE   (connection closed)
```

## Driver

`"driver": "chat"`, settings in `driver_args`: `clients`, `rooms`, `messages` (per client).

1. Waits until the port accepts connections (`ready_ms`); checks `ERR` for `MSG` before `JOIN`
   on a probe connection, then closes it.
2. Opens `clients` connections **one at a time**; client `i` sends `JOIN room<i mod rooms> c<i>`
   and waits for `OK` before the next connection is opened. All connections stay open.
3. All clients then send their `messages` lines `MSG c<i>:<seq>:<timestamp> <payload>` as fast as
   the server takes them (the payload contains non-ASCII text), while reading continuously.
4. Each client reads until it has every message of its room (`room size × messages` lines), then
   sends `QUIT` and expects `BYE`.
5. Verifies exactly-once and per-sender order for every receiver, then sends `SHUTDOWN` on a new
   connection and waits for the exit.

Reported: `msgs_per_s` (delivered lines per second), `lat_p50_ms`, `lat_p99_ms` (send → receive),
`peak_connections`, `ready_ms`, `bytes_sent`, `bytes_received`, plus wall, CPU and peak memory of
the server process.
