"""Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).

Standard library only: socketserver.ThreadingTCPServer, one thread per connection (500 threads
at the default size). Each room has a lock that is held while a message is sent to every member,
so all receivers see one room's messages in the same order and a sender's messages in the order
it sent them; joining (and replying OK) happens under the same lock, so a member gets exactly the
messages processed after its OK. Each client also has a write lock, so a reply (ERR, BYE) never
interleaves with a broadcast line. Writes to a client that has gone away are ignored.
"""
import re
import socket
import socketserver
import sys
import threading

NAME = re.compile(r"[A-Za-z0-9_-]{1,32}", re.ASCII)


class Client:
    def __init__(self, sock: socket.socket) -> None:
        self.sock = sock
        self.wlock = threading.Lock()
        self.room: str | None = None
        self.name = ""

    def send(self, data: bytes) -> None:
        with self.wlock:
            try:
                self.sock.sendall(data)
            except OSError:
                pass                              # the client has gone away


class Room:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.members: set[Client] = set()


rooms: dict[str, Room] = {}
rooms_lock = threading.Lock()
clients: set[Client] = set()
clients_lock = threading.Lock()


def room(name: str) -> Room:
    with rooms_lock:
        return rooms.setdefault(name, Room())


class Handler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        me = Client(self.request)
        with clients_lock:
            clients.add(me)
        try:
            while True:
                raw = self.rfile.readline(4098)
                if not raw:
                    break                         # disconnected without QUIT
                line = raw.rstrip(b"\n")
                if line.endswith(b"\r"):
                    line = line[:-1]
                if not self.command(me, line.decode("utf-8", "replace")):
                    break
        finally:
            self.leave(me)
            with clients_lock:
                clients.discard(me)

    def command(self, me: Client, line: str) -> bool:
        """Handles one line; returns False when the connection is to be closed."""
        if line.startswith("MSG ") and me.room is not None:
            data = f"{me.room} {me.name}: {line[4:]}\n".encode("utf-8")
            r = room(me.room)
            with r.lock:
                for member in r.members:
                    member.send(data)
        elif line.startswith("JOIN ") and me.room is None:
            parts = line.split(" ")
            if len(parts) != 3 or not NAME.fullmatch(parts[1]) or not NAME.fullmatch(parts[2]):
                me.send(b"ERR\n")
                return True
            me.name = parts[2]
            r = room(parts[1])
            with r.lock:
                me.room = parts[1]
                r.members.add(me)
                me.send(b"OK\n")
        elif line == "QUIT":
            self.leave(me)
            me.send(b"BYE\n")
            return False
        elif line == "SHUTDOWN":
            me.send(b"BYE\n")
            threading.Thread(target=self.server.shutdown).start()
            with clients_lock:
                for c in clients:
                    try:
                        c.sock.shutdown(socket.SHUT_RDWR)
                    except OSError:
                        pass
            return False
        else:
            me.send(b"ERR\n")
        return True

    @staticmethod
    def leave(me: Client) -> None:
        if me.room is not None:
            r = room(me.room)
            with r.lock:
                r.members.discard(me)
            me.room = None


class Server(socketserver.ThreadingTCPServer):
    request_queue_size = 512
    daemon_threads = True
    allow_reuse_address = False


def main() -> None:
    server = Server(("127.0.0.1", int(sys.argv[1])), Handler)
    server.serve_forever(poll_interval=0.05)
    server.server_close()


if __name__ == "__main__":
    main()
