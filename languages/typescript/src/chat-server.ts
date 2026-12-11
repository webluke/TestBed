// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// Approach: node:net createServer (non-blocking sockets on the runtime's event loop: libuv in
// Node, tokio in Deno, uSockets in Bun), backlog 511. Each connection buffers incoming bytes
// and splits them into lines at "\n" (one trailing "\r" stripped), so any TCP segmentation
// works. A room is a Set of clients; a MSG is turned into one Buffer and written to every member.
// socket.write never blocks: it queues data for a slow reader, so nothing is dropped.
//
// TypeScript notes: one thread handles every event, so a JOIN's "OK" and a MSG's broadcast are
// each queued in one step, in the order the server processed them; that gives exactly-once and
// per-sender order without locks. A MSG's text is copied as raw bytes (never decoded), so the
// broadcast line is byte-for-byte what the sender sent. Socket errors (a client that went away)
// are ignored; "close" removes the client from its room. QUIT answers BYE with socket.end(),
// which flushes queued data before closing.

import { Buffer } from "node:buffer";
import { createServer, type Socket } from "node:net";
import process from "node:process";

const NAME = /^[A-Za-z0-9_-]{1,32}$/;
const NL = 10, CR = 13;
const OK = Buffer.from("OK\n"), ERR = Buffer.from("ERR\n"), BYE = Buffer.from("BYE\n");
const MSG_PREFIX = Buffer.from("MSG ");

class Client {
  readonly socket: Socket;
  room: string | null = null; // name of the joined room
  prefix: Buffer = Buffer.alloc(0); // "<room> <name>: "
  pending: Buffer | null = null; // unfinished line bytes
  closed = false;
  constructor(socket: Socket) {
    this.socket = socket;
  }
  send(buf: Buffer): void {
    if (!this.closed && !this.socket.destroyed) this.socket.write(buf);
  }
  leave(): void {
    if (this.room !== null) {
      rooms.get(this.room)?.delete(this);
      this.room = null;
    }
  }
}

const rooms = new Map<string, Set<Client>>();
const clients = new Set<Client>();

/** Handles one line (without its line end); returns false when the connection is to close. */
function command(me: Client, line: Buffer): boolean {
  if (line.length >= 4 && line.compare(MSG_PREFIX, 0, 4, 0, 4) === 0 && me.room !== null) {
    const out = Buffer.concat([me.prefix, line.subarray(4), Buffer.of(NL)]);
    for (const member of rooms.get(me.room) ?? []) member.send(out);
    return true;
  }
  const text = line.toString("utf8");
  if (text.startsWith("JOIN ") && me.room === null) {
    const parts = text.split(" ");
    if (parts.length !== 3 || !NAME.test(parts[1]) || !NAME.test(parts[2])) {
      me.send(ERR);
      return true;
    }
    const [, roomName, name] = parts;
    me.room = roomName;
    me.prefix = Buffer.from(`${roomName} ${name}: `);
    let room = rooms.get(roomName);
    if (room === undefined) rooms.set(roomName, (room = new Set()));
    room.add(me);
    me.send(OK);
  } else if (text === "QUIT") {
    me.leave();
    me.socket.end(BYE); // flushes queued messages, then BYE, then closes
    me.closed = true;
    return false;
  } else if (text === "SHUTDOWN") {
    me.socket.end(BYE, () => process.exit(0));
    me.closed = true;
    for (const c of clients) if (c !== me) c.socket.destroy();
    server.close();
    setTimeout(() => process.exit(0), 200); // in case the end() callback never runs
    return false;
  } else {
    me.send(ERR);
  }
  return true;
}

const server = createServer((socket: Socket): void => {
  const me = new Client(socket);
  clients.add(me);
  socket.on("data", (chunk: Buffer) => {
    if (me.closed) return; // after QUIT: ignore anything else the client sends
    let data: Buffer | null = me.pending === null ? chunk : Buffer.concat([me.pending, chunk]);
    let start = 0;
    for (let nl = data.indexOf(NL); nl >= 0; nl = data.indexOf(NL, start)) {
      const end = nl > start && data[nl - 1] === CR ? nl - 1 : nl;
      const keepGoing = command(me, data.subarray(start, end));
      start = nl + 1;
      if (!keepGoing) {
        data = null;
        break;
      }
    }
    me.pending = data === null || start >= data.length ? null : Buffer.from(data.subarray(start));
  });
  socket.on("error", () => {}); // a client that went away: ignored
  socket.on("close", () => {
    me.closed = true;
    me.leave();
    clients.delete(me);
  });
});
server.listen({ port: Number(process.argv[2]), host: "127.0.0.1", backlog: 511 });
