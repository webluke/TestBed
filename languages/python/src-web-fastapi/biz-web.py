"""Task: biz-web - server-rendered customer records web app, as a FastAPI app with Jinja2 templates.

Third-party variant web-fastapi: FastAPI routes on uvicorn (h11, one asyncio loop), Jinja2
templates with autoescape (MarkupSafe escapes & < > " and '), form bodies parsed by Starlette's
request.form() through python-multipart. Handlers are `async def` and never await while they
read or replace a record, so the single event loop is the only lock that is needed. A save
replaces the whole record. FastAPI's trailing-slash redirect is off, and its 404/405 JSON is
replaced by the contract's plain-text 404, so every other method is 404 as well.
"""
import json
import sys

import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import HTMLResponse, PlainTextResponse, Response
from jinja2 import DictLoader, Environment
from starlette.background import BackgroundTask
from starlette.exceptions import HTTPException

PAGE_SIZE = 50
FIELDS = ("name", "email", "phone", "credit_limit", "notes")
MESSAGES = {
    "name": "Name must be 1 to 100 characters.",
    "email": "Email must look like name@example.com.",
    "credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
}

TEMPLATES = {
    "list.html": """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head><body>
<h1>Customers</h1>
<table data-page="{{ page }}" data-pages="{{ pages }}" data-total="{{ total }}">
<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
{% for c in rows %}<tr data-id="{{ c.id }}"><td data-field="name">{{ c.name }}</td><td data-field="email">{{ c.email }}</td><td data-field="credit_limit">{{ c.credit_limit }}</td><td data-field="active">{{ "yes" if c.active else "no" }}</td><td><a href="/customers/{{ c.id }}/edit">Edit</a></td></tr>
{% endfor %}</table>
<p>{% if page > 1 %}<a href="/?page={{ page - 1 }}">Previous</a> {% endif %}{% if page < pages %}<a href="/?page={{ page + 1 }}">Next</a>{% endif %}</p>
</body></html>
""",
    "edit.html": """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Edit customer {{ id }}</title></head><body>
<h1>Customer {{ id }}</h1>
{% if saved %}<p data-saved="1">Saved</p>
{% endif %}{% if errors %}<ul data-errors="{{ errors|length }}">
{% for f in errors %}<li data-error="{{ f }}">{{ messages[f] }}</li>
{% endfor %}</ul>
{% endif %}<form method="post" action="/customers/{{ id }}">
<label>Name <input type="text" name="name" value="{{ v.name }}"></label><br>
<label>Email <input type="text" name="email" value="{{ v.email }}"></label><br>
<label>Phone <input type="text" name="phone" value="{{ v.phone }}"></label><br>
<label>Credit limit <input type="text" name="credit_limit" value="{{ v.credit_limit }}"></label><br>
<label><input type="checkbox" name="active" value="1"{% if v.active %} checked{% endif %}> Active</label><br>
<label>Notes <textarea name="notes">{{ v.notes }}</textarea></label><br>
<button type="submit">Save</button>
</form>
<p><a href="/">Back to the list</a></p>
</body></html>
""",
}

env = Environment(loader=DictLoader(TEMPLATES), autoescape=True)
list_template = env.get_template("list.html")
edit_template = env.get_template("edit.html")

customers: dict[int, dict] = {}
ids: list[int] = []
app = FastAPI(redirect_slashes=False, openapi_url=None, docs_url=None, redoc_url=None)
server: uvicorn.Server
# The selector event loop on every OS. uvicorn's default on Windows is the Proactor loop, whose
# _call_connection_lost can raise on a connection the client reset (the harness closes with RST);
# it then skips Server._detach, and uvicorn's final server.wait_closed() never returns.
LOOP = "asyncio:SelectorEventLoop"


def validate(name: str, email: str, credit: str) -> list[str]:
    """The shared rules of biz-desktop and biz-web; returns failing fields in order."""
    errors = []
    if not 1 <= len(name) <= 100:                 # len() counts code points
        errors.append("name")
    at = email.find("@")
    domain = email[at + 1:]
    if email.count("@") != 1 or at < 1 or "." not in domain[1:-1]:
        errors.append("email")
    if not (1 <= len(credit) <= 7 and all("0" <= c <= "9" for c in credit) and int(credit) <= 1_000_000):
        errors.append("credit_limit")
    return errors


def parse_id(text: str) -> int:
    if text.isascii() and text.isdigit() and int(text) in customers:
        return int(text)
    raise HTTPException(404)


def edit_page(status: int, cid: int, v: dict, saved: bool = False, errors: list[str] = ()) -> HTMLResponse:
    return HTMLResponse(edit_template.render(id=cid, v=v, saved=saved, errors=errors, messages=MESSAGES),
                        status_code=status)


@app.get("/")
async def list_page(request: Request) -> HTMLResponse:
    pages = (len(ids) + PAGE_SIZE - 1) // PAGE_SIZE
    p = request.query_params.get("page", "1")        # last value wins; a blank page= is 404
    if not (p.isascii() and p.isdigit() and 1 <= int(p) <= pages):
        raise HTTPException(404)
    page = int(p)
    rows = [customers[i] for i in ids[(page - 1) * PAGE_SIZE:page * PAGE_SIZE]]
    return HTMLResponse(list_template.render(page=page, pages=pages, total=len(ids), rows=rows))


@app.get("/customers/{cid}/edit")
async def edit(cid: str, request: Request) -> HTMLResponse:
    c = customers[parse_id(cid)]
    v = dict(c, credit_limit=str(c["credit_limit"]))
    return edit_page(200, c["id"], v, saved=request.query_params.get("saved") == "1")


@app.post("/customers/{cid}")
async def save(cid: str, request: Request) -> Response:
    form = await request.form()                       # read the body before deciding on 404
    key = parse_id(cid)
    v = {k: form.get(k, "") for k in FIELDS}
    v["active"] = "active" in form
    errors = validate(v["name"], v["email"], v["credit_limit"])
    if errors:
        return edit_page(422, key, v, errors=errors)
    customers[key] = dict(v, id=key, credit_limit=int(v["credit_limit"]))
    return Response(status_code=303, headers={"Location": f"/customers/{key}/edit?saved=1"})


@app.get("/shutdown")
async def shutdown() -> PlainTextResponse:
    return PlainTextResponse("bye", background=BackgroundTask(stop))


async def stop() -> None:
    server.should_exit = True


@app.exception_handler(HTTPException)
async def not_found(request, exc) -> PlainTextResponse:
    # Unknown paths and ids (404) and other methods (405) are all "Not Found" in the contract.
    return PlainTextResponse("Not Found", status_code=404)


def main() -> None:
    global server
    port, path = int(sys.argv[1]), sys.argv[2]
    with open(path, encoding="utf-8") as f:
        for c in json.load(f)["customers"]:
            customers[c["id"]] = c
    ids.extend(sorted(customers))
    config = uvicorn.Config(app, host="127.0.0.1", port=port, http="h11", loop=LOOP, ws="none",
                            lifespan="off", log_level="warning", access_log=False, backlog=128)
    server = uvicorn.Server(config)
    server.run()


if __name__ == "__main__":
    main()
