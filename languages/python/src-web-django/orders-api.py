"""Task: orders-api - JSON REST service for orders with an append-only journal, as a Django app.

Third-party variant web-django: Django configured in this file as a WSGI application on waitress
with 4 worker threads; see http.py for the settings, the raw-path middleware and the shutdown.
Bodies are read from request.body and parsed with json.loads: the contract checks the order id
before the body (404 before 400) and wants 400 bad_request for any body of the wrong shape, and
the type checks reject everything that is not a plain JSON integer (2.0, true, "2"). Responses
are JsonResponse with separators (",", ":"). The views dispatch on request.method themselves, so
any other method is 404, not Django's 405.

One lock guards the orders, the id counter and the journal: a change takes the lock, applies the
change, appends its journal line and flushes it to the OS (no fsync), then releases the lock and
answers. So ids are dense and the journal order is the order of the changes.
"""
import json
import os
import re
import sys
import threading

import django
from django.conf import settings
from django.http import Http404, HttpResponse, JsonResponse
from django.urls import path

settings.configure(
    DEBUG=False, SECRET_KEY="benchmark", ALLOWED_HOSTS=["127.0.0.1", "localhost"], ROOT_URLCONF=__name__,
    INSTALLED_APPS=[], DATABASES={}, USE_I18N=False, APPEND_SLASH=False,
    MIDDLEWARE=[f"{__name__}.exact_path", "django.middleware.common.CommonMiddleware"],
    LOGGING={"version": 1, "loggers": {"django": {"level": "ERROR"}}},
)
django.setup()

from django.core.wsgi import get_wsgi_application  # noqa: E402  (needs the settings above)
from waitress.server import create_server  # noqa: E402

server = None


def exact_path(get_response):
    def middleware(request):
        if request.META.get("REQUEST_URI", "").startswith("//"):
            raise Http404
        return get_response(request)
    return middleware


def text(body: str, status: int = 200) -> HttpResponse:
    return HttpResponse(body, status=status, content_type="text/plain; charset=utf-8")


SKU = re.compile(r"[A-Z]{3}-[0-9]{4}", re.ASCII)
TRANSITIONS = {("new", "paid"), ("paid", "shipped"), ("new", "cancelled")}
STATUSES = {"new", "paid", "shipped", "cancelled"}
COMPACT = {"separators": (",", ":"), "ensure_ascii": False}

customer_ids: set[int] = set()
orders: dict[int, dict] = {}                  # id -> order (field order = JSON field order)
by_customer: dict[int, list[int]] = {}        # customer id -> order ids, ascending
next_id = 1
lock = threading.Lock()
journal = None


def dumps(obj) -> str:
    return json.dumps(obj, **COMPACT)


def is_int(v) -> bool:
    return type(v) is int                     # bool is a subclass of int; floats are not ints


def apply_create(order: dict) -> None:
    global next_id
    orders[order["id"]] = order
    by_customer.setdefault(order["customer_id"], []).append(order["id"])
    next_id = max(next_id, order["id"] + 1)


def replay(path_: str) -> None:
    if not os.path.exists(path_):
        return
    with open(path_, "rb") as f:
        data = f.read()
    for line in data.split(b"\n")[:-1]:      # a last line without "\n" is ignored
        entry = json.loads(line)
        if entry["op"] == "create":
            apply_create(entry["order"])
        else:
            orders[entry["id"]]["status"] = entry["status"]


def write_journal(entry: dict) -> None:
    journal.write(dumps(entry).encode("utf-8") + b"\n")
    journal.flush()


def reply(status: int, data: dict, location: str | None = None) -> JsonResponse:
    resp = JsonResponse(data, status=status, json_dumps_params=COMPACT)
    if location:
        resp["Location"] = location
    return resp


def error(status: int, code: str) -> JsonResponse:
    return reply(status, {"error": code})


def path_id(text_: str) -> int | None:
    return int(text_) if text_.isascii() and text_.isdigit() else None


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


def create(request) -> JsonResponse:
    if request.method != "POST":
        raise Http404
    req = check_order(request.body)
    if isinstance(req, tuple):
        return error(*req)
    lines = [{"sku": l["sku"], "qty": l["qty"]} for l in req["lines"]]
    with lock:
        order = {"id": next_id, "customer_id": req["customer_id"], "status": "new",
                 "lines": lines, "total_qty": sum(l["qty"] for l in lines)}
        apply_create(order)
        write_journal({"op": "create", "order": order})
        resp = reply(201, order, location=f"/orders/{order['id']}")
    return resp


def order(request, oid: str) -> JsonResponse:
    if request.method == "GET":
        with lock:
            found = orders.get(path_id(oid))
            return reply(200, found) if found else error(404, "not_found")
    if request.method != "PATCH":
        raise Http404
    body = request.body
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
        found = orders[key]
        if (found["status"], status) not in TRANSITIONS:
            return error(409, "invalid_transition")
        found["status"] = status
        write_journal({"op": "status", "id": key, "status": status})
        return reply(200, found)


def customer_orders(request, cid: str) -> JsonResponse:
    if request.method != "GET":
        raise Http404
    customer = path_id(cid)
    if customer not in customer_ids:
        return error(404, "not_found")
    limit = request.GET.get("limit", "10")              # last value wins
    if not (limit.isascii() and limit.isdigit() and 1 <= int(limit) <= 100):
        return error(400, "bad_request")
    with lock:
        ids = by_customer.get(customer, [])[-int(limit):][::-1]
        return reply(200, {"customer_id": customer, "orders": [orders[i] for i in ids]})


class Bye(HttpResponse):
    def close(self) -> None:
        super().close()
        server.trigger.pull_trigger(server.close)     # see http.py


def shutdown(request) -> HttpResponse:
    if request.method != "GET":
        raise Http404
    return Bye("bye", content_type="text/plain; charset=utf-8")


def handler404(request, exception) -> JsonResponse:
    # Unknown paths (and other methods) are 404 not_found in the contract.
    return error(404, "not_found")


urlpatterns = [path("orders", create), path("orders/<str:oid>", order),
               path("customers/<str:cid>/orders", customer_orders), path("shutdown", shutdown)]


def main() -> None:
    global journal, server
    port, customers_path, journal_path = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    with open(customers_path, encoding="utf-8") as f:
        customer_ids.update(c["id"] for c in json.load(f)["customers"])
    replay(journal_path)
    journal = open(journal_path, "ab")
    server = create_server(get_wsgi_application(), host="127.0.0.1", port=port, backlog=128)
    server.run()
    server.task_dispatcher.shutdown()
    journal.close()


if __name__ == "__main__":
    main()
