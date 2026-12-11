"""Task: orders-api - JSON REST service for orders with a status workflow and an append-only
journal that is replayed on start-up.

Standard library only: http.server (ThreadingHTTPServer, one thread per connection), json, re.
One lock guards the orders, the id counter and the journal: a change takes the lock, applies the
change, appends its journal line and flushes it to the OS (file.flush(), no fsync), then releases
the lock and answers. So ids are dense and the journal order is the order of the changes.
Python's json accepts NaN/Infinity and turns 2.0 into a float; the type checks below reject
everything that is not a plain JSON integer (bool is a subclass of int, so it is excluded too).
"""
import json
import os
import re
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl

SKU = re.compile(r"[A-Z]{3}-[0-9]{4}", re.ASCII)
TRANSITIONS = {("new", "paid"), ("paid", "shipped"), ("new", "cancelled")}
STATUSES = {"new", "paid", "shipped", "cancelled"}

customer_ids: set[int] = set()
orders: dict[int, dict] = {}                  # id -> order (field order = JSON field order)
by_customer: dict[int, list[int]] = {}        # customer id -> order ids, ascending
next_id = 1
lock = threading.Lock()
journal = None


def dumps(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))


def is_int(v) -> bool:
    return type(v) is int


def apply_create(order: dict) -> None:
    global next_id
    orders[order["id"]] = order
    by_customer.setdefault(order["customer_id"], []).append(order["id"])
    next_id = max(next_id, order["id"] + 1)


def replay(path: str) -> None:
    if not os.path.exists(path):
        return
    with open(path, "rb") as f:
        data = f.read()
    for line in data.split(b"\n")[:-1]:       # a last line without "\n" is ignored
        entry = json.loads(line)
        if entry["op"] == "create":
            apply_create(entry["order"])
        else:
            orders[entry["id"]]["status"] = entry["status"]


def write_journal(entry: dict) -> None:
    journal.write(dumps(entry).encode("utf-8") + b"\n")
    journal.flush()


class BadRequest(Exception):
    pass


def check_order(body: bytes) -> tuple[int, str] | dict:
    """Returns (status, error code) or the validated request."""
    try:
        req = json.loads(body)
    except ValueError:
        return 400, "bad_request"
    if not isinstance(req, dict) or not is_int(req.get("customer_id")) or not isinstance(req.get("lines"), list):
        return 400, "bad_request"
    for line in req["lines"]:
        if not isinstance(line, dict) or not isinstance(line.get("sku"), str) or not is_int(line.get("qty")):
            return 400, "bad_request"
    if req["customer_id"] not in customer_ids:
        return 422, "unknown_customer"
    if not 1 <= len(req["lines"]) <= 50:
        return 422, "invalid_lines"
    for line in req["lines"]:
        if not SKU.fullmatch(line["sku"]):
            return 422, "invalid_sku"
        if not 1 <= line["qty"] <= 999:
            return 422, "invalid_qty"
    return req


def path_id(text: str) -> int | None:
    return int(text) if text.isascii() and text.isdigit() else None


class Handler(BaseHTTPRequestHandler):
    # http.server sends the header block and the body in two socket writes. Without TCP_NODELAY
    # the second small write waits on the peer's delayed ACK (about 40 ms per connection on macOS).
    disable_nagle_algorithm = True

    def do_GET(self) -> None:
        # The raw request target: http.server collapses a leading "//" in self.path (Python >= 3.12),
        # and urllib's urlsplit would read "//x" as a host name; the contract matches paths exactly.
        path, _, qs = self.requestline.split(" ")[1].partition("?")
        segs = path.split("/")
        if path == "/shutdown":
            self.reply(200, b"bye", "text/plain")
            threading.Thread(target=self.server.shutdown).start()
        elif len(segs) == 3 and segs[1] == "orders":
            oid = path_id(segs[2])
            with lock:
                order = orders.get(oid)
                text = dumps(order) if order else None
            self.json(200, text) if text else self.error(404, "not_found")
        elif len(segs) == 4 and segs[1] == "customers" and segs[3] == "orders":
            cid = path_id(segs[2])
            if cid not in customer_ids:
                return self.error(404, "not_found")
            limit = dict(parse_qsl(qs, keep_blank_values=True)).get("limit", "10")
            if not (limit.isascii() and limit.isdigit() and 1 <= int(limit) <= 100):
                return self.error(400, "bad_request")
            with lock:
                ids = by_customer.get(cid, [])[-int(limit):][::-1]
                text = dumps({"customer_id": cid, "orders": [orders[i] for i in ids]})
            self.json(200, text)
        else:
            self.error(404, "not_found")

    def do_POST(self) -> None:
        body = self.body()
        if self.path != "/orders":
            return self.error(404, "not_found")
        req = check_order(body)
        if isinstance(req, tuple):
            return self.error(*req)
        lines = [{"sku": l["sku"], "qty": l["qty"]} for l in req["lines"]]
        with lock:
            order = {"id": next_id, "customer_id": req["customer_id"], "status": "new",
                     "lines": lines, "total_qty": sum(l["qty"] for l in lines)}
            apply_create(order)
            write_journal({"op": "create", "order": order})
            text = dumps(order)
        self.json(201, text, location=f"/orders/{order['id']}")

    def do_PATCH(self) -> None:
        body = self.body()
        segs = self.path.split("/")
        oid = path_id(segs[2]) if len(segs) == 3 and segs[1] == "orders" else None
        if oid is None or oid not in orders:
            return self.error(404, "not_found")
        try:
            req = json.loads(body)
        except ValueError:
            req = None
        status = req.get("status") if isinstance(req, dict) else None
        if not isinstance(status, str) or status not in STATUSES:
            return self.error(400, "bad_request")
        with lock:
            order = orders[oid]
            if (order["status"], status) not in TRANSITIONS:
                text = None
            else:
                order["status"] = status
                write_journal({"op": "status", "id": oid, "status": status})
                text = dumps(order)
        self.json(200, text) if text else self.error(409, "invalid_transition")

    def __getattr__(self, name: str):
        # http.server answers a method without a do_<METHOD> handler with 501; the contract says
        # every other method (DELETE, PUT, ...) is 404 not_found, so supply that handler instead.
        if name.startswith("do_"):
            return lambda: (self.body(), self.error(404, "not_found"))
        raise AttributeError(name)

    def body(self) -> bytes:
        return self.rfile.read(int(self.headers.get("Content-Length", "0")))

    def error(self, status: int, code: str) -> None:
        self.json(status, dumps({"error": code}))

    def json(self, status: int, text: str, location: str | None = None) -> None:
        self.reply(status, text.encode("utf-8"), "application/json", location)

    def reply(self, status: int, body: bytes, ctype: str, location: str | None = None) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        if location:
            self.send_header("Location", location)
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args) -> None:   # keep stderr quiet
        pass


class Server(ThreadingHTTPServer):
    request_queue_size = 128
    daemon_threads = True

    def server_bind(self) -> None:
        # HTTPServer.server_bind also looks up the host's FQDN, which can take ~0.5 s; skip it.
        self.socket.bind(self.server_address)
        self.server_address = self.socket.getsockname()


def main() -> None:
    global journal
    port, customers_path, journal_path = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    with open(customers_path, encoding="utf-8") as f:
        customer_ids.update(c["id"] for c in json.load(f)["customers"])
    replay(journal_path)
    journal = open(journal_path, "ab")
    server = Server(("127.0.0.1", port), Handler)
    server.serve_forever(poll_interval=0.05)
    server.server_close()
    journal.close()


if __name__ == "__main__":
    main()
