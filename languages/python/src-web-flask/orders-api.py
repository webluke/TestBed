"""Task: orders-api - JSON REST service for orders with an append-only journal, as a Flask app.

Third-party variant web-flask: Flask routes (Werkzeug) behind waitress with 4 worker threads (its
default); see http.py for why waitress. Bodies are parsed with json.loads on the raw request
data rather than request.get_json(), because the contract checks the order id before the body
(404 before 400) and wants 400 bad_request for any body that is not the right shape; the type
checks reject everything that is not a plain JSON integer (2.0, true, "2"). Responses are
json.dumps with separators (",", ":"); Flask's jsonify would add a newline.

One lock guards the orders, the id counter and the journal: a change takes the lock, applies the
change, appends its journal line and flushes it to the OS (no fsync), then releases the lock and
answers. So ids are dense and the journal order is the order of the changes.
"""
import json
import os
import re
import sys
import threading

from flask import Flask, Response, abort, request
from waitress.server import create_server

SKU = re.compile(r"[A-Z]{3}-[0-9]{4}", re.ASCII)
TRANSITIONS = {("new", "paid"), ("paid", "shipped"), ("new", "cancelled")}
STATUSES = {"new", "paid", "shipped", "cancelled"}

customer_ids: set[int] = set()
orders: dict[int, dict] = {}                  # id -> order (field order = JSON field order)
by_customer: dict[int, list[int]] = {}        # customer id -> order ids, ascending
next_id = 1
lock = threading.Lock()
journal = None
server = None
app = Flask(__name__)
app.url_map.merge_slashes = False


def dumps(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))


def is_int(v) -> bool:
    return type(v) is int                     # bool is a subclass of int; floats are not ints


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


def reply(status: int, text: str, location: str | None = None) -> Response:
    headers = {"Location": location} if location else None
    return Response(text, status=status, mimetype="application/json", headers=headers)


def error(status: int, code: str) -> Response:
    return reply(status, dumps({"error": code}))


def path_id(text: str) -> int | None:
    return int(text) if text.isascii() and text.isdigit() else None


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



@app.before_request
def exact_path() -> None:
    # waitress and Werkzeug both collapse extra leading slashes ("//" would route as "/"); the
    # contract matches paths exactly, so a raw request target that starts with "//" is 404.
    if request.environ.get("REQUEST_URI", "").startswith("//"):
        abort(404)

@app.post("/orders")
def create() -> Response:
    req = check_order(request.get_data())
    if isinstance(req, tuple):
        return error(*req)
    lines = [{"sku": l["sku"], "qty": l["qty"]} for l in req["lines"]]
    with lock:
        order = {"id": next_id, "customer_id": req["customer_id"], "status": "new",
                 "lines": lines, "total_qty": sum(l["qty"] for l in lines)}
        apply_create(order)
        write_journal({"op": "create", "order": order})
        text = dumps(order)
    return reply(201, text, location=f"/orders/{order['id']}")


@app.get("/orders/<oid>")
def read(oid: str) -> Response:
    with lock:
        order = orders.get(path_id(oid))
        text = dumps(order) if order else None
    return reply(200, text) if text else error(404, "not_found")


@app.patch("/orders/<oid>")
def change(oid: str) -> Response:
    body = request.get_data()
    key = path_id(oid)
    if key not in orders:
        return error(404, "not_found")
    try:
        req = json.loads(body)
    except ValueError:
        req = None
    status = req.get("status") if isinstance(req, dict) else None
    if not isinstance(status, str) or status not in STATUSES:
        return error(400, "bad_request")
    with lock:
        order = orders[key]
        if (order["status"], status) not in TRANSITIONS:
            text = None
        else:
            order["status"] = status
            write_journal({"op": "status", "id": key, "status": status})
            text = dumps(order)
    return reply(200, text) if text else error(409, "invalid_transition")


@app.get("/customers/<cid>/orders")
def customer_orders(cid: str) -> Response:
    customer = path_id(cid)
    if customer not in customer_ids:
        return error(404, "not_found")
    values = request.args.getlist("limit")             # last value wins
    limit = values[-1] if values else "10"
    if not (limit.isascii() and limit.isdigit() and 1 <= int(limit) <= 100):
        return error(400, "bad_request")
    with lock:
        ids = by_customer.get(customer, [])[-int(limit):][::-1]
        text = dumps({"customer_id": customer, "orders": [orders[i] for i in ids]})
    return reply(200, text)


@app.get("/shutdown")
def shutdown() -> Response:
    resp = Response("bye", mimetype="text/plain")
    resp.call_on_close(lambda: server.trigger.pull_trigger(server.close))   # see http.py
    return resp


@app.errorhandler(404)
@app.errorhandler(405)
def not_found(_e) -> Response:
    # Unknown paths (404) and other methods (405) are both 404 not_found in the contract.
    return error(404, "not_found")


def main() -> None:
    global journal, server
    port, customers_path, journal_path = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    with open(customers_path, encoding="utf-8") as f:
        customer_ids.update(c["id"] for c in json.load(f)["customers"])
    replay(journal_path)
    journal = open(journal_path, "ab")
    server = create_server(app, host="127.0.0.1", port=port, backlog=128)
    server.run()
    server.task_dispatcher.shutdown()
    journal.close()


if __name__ == "__main__":
    main()
