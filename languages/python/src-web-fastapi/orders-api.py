"""Task: orders-api - JSON REST service for orders with an append-only journal, as a FastAPI app.

Third-party variant web-fastapi: FastAPI routes on uvicorn (h11, one asyncio loop); request and
response bodies are pydantic models. Request bodies are validated by hand-called
model_validate_json rather than FastAPI's automatic body parameters, because the contract checks
the order id before the body (404 before 400) and answers 400 bad_request instead of FastAPI's
422. StrictInt/StrictStr give the contract's types: 2.0, 2e0, "2" and true are not integers.
Responses are model_dump_json(), which keeps the declared field order and writes no spaces.

All handlers are `async def` and do not await between taking an id, changing the state and
writing the journal line, so the event loop serialises the changes: ids are dense and the journal
order is the order of the changes. Each line is written and flushed to the OS (no fsync) before
the response is returned.
"""
import json
import os
import re
import sys
from typing import Literal

import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import PlainTextResponse, Response
from pydantic import BaseModel, StrictInt, StrictStr, ValidationError
from starlette.background import BackgroundTask
from starlette.exceptions import HTTPException

SKU = re.compile(r"[A-Z]{3}-[0-9]{4}", re.ASCII)
TRANSITIONS = {("new", "paid"), ("paid", "shipped"), ("new", "cancelled")}
STATUSES = {"new", "paid", "shipped", "cancelled"}
# See http.py: the selector loop avoids a Proactor bug that can hang uvicorn's shutdown on Windows.
LOOP = "asyncio:SelectorEventLoop"


class LineIn(BaseModel):
    sku: StrictStr
    qty: StrictInt


class OrderIn(BaseModel):
    customer_id: StrictInt
    lines: list[LineIn]


class StatusIn(BaseModel):
    status: StrictStr


class Line(BaseModel):
    sku: str
    qty: int


class Order(BaseModel):
    id: int
    customer_id: int
    status: str
    lines: list[Line]
    total_qty: int


class CustomerOrders(BaseModel):
    customer_id: int
    orders: list[Order]


class CreateEntry(BaseModel):
    op: Literal["create"] = "create"
    order: Order


class StatusEntry(BaseModel):
    op: Literal["status"] = "status"
    id: int
    status: str


customer_ids: set[int] = set()
orders: dict[int, Order] = {}
by_customer: dict[int, list[int]] = {}        # customer id -> order ids, ascending
next_id = 1
journal = None
app = FastAPI(redirect_slashes=False, openapi_url=None, docs_url=None, redoc_url=None)
server: uvicorn.Server


def apply_create(order: Order) -> None:
    global next_id
    orders[order.id] = order
    by_customer.setdefault(order.customer_id, []).append(order.id)
    next_id = max(next_id, order.id + 1)


def replay(path: str) -> None:
    if not os.path.exists(path):
        return
    with open(path, "rb") as f:
        data = f.read()
    for line in data.split(b"\n")[:-1]:       # a last line without "\n" is ignored
        entry = json.loads(line)
        if entry["op"] == "create":
            apply_create(Order.model_validate(entry["order"]))
        else:
            orders[entry["id"]].status = entry["status"]


def write_journal(entry: BaseModel) -> None:
    journal.write(entry.model_dump_json().encode("utf-8") + b"\n")
    journal.flush()


def reply(status: int, body: str, location: str | None = None) -> Response:
    headers = {"Location": location} if location else None
    return Response(body, status_code=status, media_type="application/json", headers=headers)


def error(status: int, code: str) -> Response:
    return reply(status, json.dumps({"error": code}, separators=(",", ":")))


def path_id(text: str) -> int | None:
    return int(text) if text.isascii() and text.isdigit() else None


@app.post("/orders")
async def create(request: Request) -> Response:
    try:
        req = OrderIn.model_validate_json(await request.body())
    except ValidationError:
        return error(400, "bad_request")
    if req.customer_id not in customer_ids:
        return error(422, "unknown_customer")
    if not 1 <= len(req.lines) <= 50:
        return error(422, "invalid_lines")
    for line in req.lines:
        if not SKU.fullmatch(line.sku):
            return error(422, "invalid_sku")
        if not 1 <= line.qty <= 999:
            return error(422, "invalid_qty")
    lines = [Line(sku=l.sku, qty=l.qty) for l in req.lines]
    order = Order(id=next_id, customer_id=req.customer_id, status="new", lines=lines,
                  total_qty=sum(l.qty for l in lines))
    apply_create(order)
    write_journal(CreateEntry(order=order))
    return reply(201, order.model_dump_json(), location=f"/orders/{order.id}")


@app.get("/orders/{oid}")
async def read(oid: str) -> Response:
    order = orders.get(path_id(oid))
    return reply(200, order.model_dump_json()) if order else error(404, "not_found")


@app.patch("/orders/{oid}")
async def change(oid: str, request: Request) -> Response:
    body = await request.body()
    order = orders.get(path_id(oid))
    if order is None:
        return error(404, "not_found")
    try:
        status = StatusIn.model_validate_json(body).status
    except ValidationError:
        return error(400, "bad_request")
    if status not in STATUSES:
        return error(400, "bad_request")
    if (order.status, status) not in TRANSITIONS:
        return error(409, "invalid_transition")
    order.status = status
    write_journal(StatusEntry(id=order.id, status=status))
    return reply(200, order.model_dump_json())


@app.get("/customers/{cid}/orders")
async def customer_orders(cid: str, request: Request) -> Response:
    customer = path_id(cid)
    if customer not in customer_ids:
        return error(404, "not_found")
    limit = request.query_params.get("limit", "10")   # last value wins
    if not (limit.isascii() and limit.isdigit() and 1 <= int(limit) <= 100):
        return error(400, "bad_request")
    ids = by_customer.get(customer, [])[-int(limit):][::-1]
    return reply(200, CustomerOrders(customer_id=customer, orders=[orders[i] for i in ids]).model_dump_json())


@app.get("/shutdown")
async def shutdown() -> PlainTextResponse:
    return PlainTextResponse("bye", background=BackgroundTask(stop))


async def stop() -> None:
    server.should_exit = True


@app.exception_handler(HTTPException)
async def not_found(request, exc) -> Response:
    # Unknown paths (404) and other methods (405) are both 404 not_found in the contract.
    return error(404, "not_found")


def main() -> None:
    global journal, server
    port, customers_path, journal_path = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    with open(customers_path, encoding="utf-8") as f:
        customer_ids.update(c["id"] for c in json.load(f)["customers"])
    replay(journal_path)
    journal = open(journal_path, "ab")
    config = uvicorn.Config(app, host="127.0.0.1", port=port, http="h11", loop=LOOP, ws="none",
                            lifespan="off", log_level="warning", access_log=False, backlog=128)
    server = uvicorn.Server(config)
    server.run()
    journal.close()


if __name__ == "__main__":
    main()
