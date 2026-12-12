"""Task: biz-web - server-rendered customer records web app, as a Flask app with Jinja2 templates.

Third-party variant web-flask: Flask routes (Werkzeug) behind waitress, a pure-Python WSGI server
with 4 worker threads (its default); see http.py for why waitress and not gunicorn. Templates are
Jinja2, compiled once from Flask's own environment with autoescape on (MarkupSafe escapes
& < > " and '). Form bodies are parsed by Werkzeug (urlencoded, UTF-8).
Query and form keys use the last value when repeated, as the contract says, so the code reads
getlist(...)[-1] rather than .get(), which returns the first. A lock guards the records: worker
threads run requests in parallel. A save replaces the whole record.
"""
import json
import sys
import threading

from flask import Flask, Response, abort, request
from waitress.server import create_server

PAGE_SIZE = 50
FIELDS = ("name", "email", "phone", "credit_limit", "notes")
MESSAGES = {
    "name": "Name must be 1 to 100 characters.",
    "email": "Email must look like name@example.com.",
    "credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
}

LIST = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head><body>
<h1>Customers</h1>
<table data-page="{{ page }}" data-pages="{{ pages }}" data-total="{{ total }}">
<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
{% for c in rows %}<tr data-id="{{ c.id }}"><td data-field="name">{{ c.name }}</td><td data-field="email">{{ c.email }}</td><td data-field="credit_limit">{{ c.credit_limit }}</td><td data-field="active">{{ "yes" if c.active else "no" }}</td><td><a href="/customers/{{ c.id }}/edit">Edit</a></td></tr>
{% endfor %}</table>
<p>{% if page > 1 %}<a href="/?page={{ page - 1 }}">Previous</a> {% endif %}{% if page < pages %}<a href="/?page={{ page + 1 }}">Next</a>{% endif %}</p>
</body></html>
"""
EDIT = """<!DOCTYPE html>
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
"""

app = Flask(__name__)
app.url_map.merge_slashes = False
# Flask's own Jinja2 environment: autoescape is on for templates compiled through it.
app.jinja_env.autoescape = True
list_template = app.jinja_env.from_string(LIST)
edit_template = app.jinja_env.from_string(EDIT)

customers: dict[int, dict] = {}
ids: list[int] = []
lock = threading.Lock()
server = None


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
    abort(404)


def last(multidict, key: str, default: str | None = "") -> str | None:
    values = multidict.getlist(key)
    return values[-1] if values else default


def html(body: str, status: int = 200) -> Response:
    return Response(body, status=status, mimetype="text/html")


def edit_page(status: int, cid: int, v: dict, saved: bool = False, errors: list[str] = ()) -> Response:
    return html(edit_template.render(id=cid, v=v, saved=saved, errors=errors, messages=MESSAGES), status)



@app.before_request
def exact_path() -> None:
    # waitress and Werkzeug both collapse extra leading slashes ("//" would route as "/"); the
    # contract matches paths exactly, so a raw request target that starts with "//" is 404.
    if request.environ.get("REQUEST_URI", "").startswith("//"):
        abort(404)

@app.get("/")
def list_page() -> Response:
    pages = (len(ids) + PAGE_SIZE - 1) // PAGE_SIZE
    p = last(request.args, "page", "1")
    if not (p.isascii() and p.isdigit() and 1 <= int(p) <= pages):
        abort(404)
    page = int(p)
    with lock:
        rows = [customers[i] for i in ids[(page - 1) * PAGE_SIZE:page * PAGE_SIZE]]
    return html(list_template.render(page=page, pages=pages, total=len(ids), rows=rows))


@app.get("/customers/<cid>/edit")
def edit(cid: str) -> Response:
    with lock:
        c = customers[parse_id(cid)]
    v = dict(c, credit_limit=str(c["credit_limit"]))
    return edit_page(200, c["id"], v, saved=last(request.args, "saved") == "1")


@app.post("/customers/<cid>")
def save(cid: str) -> Response:
    form = request.form                               # read the body before deciding on 404
    key = parse_id(cid)
    v = {k: last(form, k) for k in FIELDS}
    v["active"] = "active" in form
    errors = validate(v["name"], v["email"], v["credit_limit"])
    if errors:
        return edit_page(422, key, v, errors=errors)
    with lock:
        customers[key] = dict(v, id=key, credit_limit=int(v["credit_limit"]))
    return Response(status=303, headers={"Location": f"/customers/{key}/edit?saved=1"})


@app.get("/shutdown")
def shutdown() -> Response:
    resp = Response("bye", mimetype="text/plain")
    resp.call_on_close(lambda: server.trigger.pull_trigger(server.close))   # see http.py
    return resp


@app.errorhandler(404)
@app.errorhandler(405)
def not_found(_e) -> Response:
    # Unknown paths and ids (404) and other methods (405) are all "Not Found" in the contract.
    return Response("Not Found", status=404, mimetype="text/plain")


def main() -> None:
    global server
    port, path = int(sys.argv[1]), sys.argv[2]
    with open(path, encoding="utf-8") as f:
        for c in json.load(f)["customers"]:
            customers[c["id"]] = c
    ids.extend(sorted(customers))
    server = create_server(app, host="127.0.0.1", port=port, backlog=128)
    server.run()
    server.task_dispatcher.shutdown()


if __name__ == "__main__":
    main()
