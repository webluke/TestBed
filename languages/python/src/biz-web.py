"""Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
urlencoded posts, 303 after a save, 422 with errors).

Standard library only: http.server (ThreadingHTTPServer: one thread per connection), html.escape
for the templates (it escapes & < > " and '), urllib.parse.parse_qsl for form bodies, json for the
customers file. Templates are plain f-strings. Customers live in a dict guarded by one lock;
a save replaces the whole record, so readers always see either the old or the new version.
BaseHTTPRequestHandler speaks HTTP/1.0, so every connection closes after its response.
"""
import json
import sys
import threading
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl

PAGE_SIZE = 50
customers: dict[int, dict] = {}
ids: list[int] = []
lock = threading.Lock()

MESSAGES = {
    "name": "Name must be 1 to 100 characters.",
    "email": "Email must look like name@example.com.",
    "credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
}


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


def list_page(page: int, pages: int) -> str:
    rows = []
    with lock:
        chunk = [customers[i] for i in ids[(page - 1) * PAGE_SIZE:page * PAGE_SIZE]]
    for c in chunk:
        rows.append(
            f'<tr data-id="{c["id"]}"><td data-field="name">{escape(c["name"])}</td>'
            f'<td data-field="email">{escape(c["email"])}</td>'
            f'<td data-field="credit_limit">{c["credit_limit"]}</td>'
            f'<td data-field="active">{"yes" if c["active"] else "no"}</td>'
            f'<td><a href="/customers/{c["id"]}/edit">Edit</a></td></tr>')
    nav = []
    if page > 1:
        nav.append(f'<a href="/?page={page - 1}">Previous</a>')
    if page < pages:
        nav.append(f'<a href="/?page={page + 1}">Next</a>')
    body = "\n".join(rows)
    return (f'<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Customers</title></head><body>\n'
            f'<h1>Customers</h1>\n'
            f'<table data-page="{page}" data-pages="{pages}" data-total="{len(ids)}">\n'
            f'<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n'
            f'{body}\n</table>\n<p>{" ".join(nav)}</p>\n</body></html>\n')


def edit_page(cid: int, v: dict, saved: bool = False, errors: list[str] = ()) -> str:
    """v holds the six form values as text (credit_limit) and bool (active)."""
    parts = [f'<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Edit customer {cid}</title></head><body>\n'
             f'<h1>Customer {cid}</h1>\n']
    if saved:
        parts.append('<p data-saved="1">Saved</p>\n')
    if errors:
        items = "\n".join(f'<li data-error="{f}">{MESSAGES[f]}</li>' for f in errors)
        parts.append(f'<ul data-errors="{len(errors)}">\n{items}\n</ul>\n')
    checked = " checked" if v["active"] else ""
    parts.append(
        f'<form method="post" action="/customers/{cid}">\n'
        f'<label>Name <input type="text" name="name" value="{escape(v["name"])}"></label><br>\n'
        f'<label>Email <input type="text" name="email" value="{escape(v["email"])}"></label><br>\n'
        f'<label>Phone <input type="text" name="phone" value="{escape(v["phone"])}"></label><br>\n'
        f'<label>Credit limit <input type="text" name="credit_limit" value="{escape(v["credit_limit"])}"></label><br>\n'
        f'<label><input type="checkbox" name="active" value="1"{checked}> Active</label><br>\n'
        f'<label>Notes <textarea name="notes">{escape(v["notes"])}</textarea></label><br>\n'
        f'<button type="submit">Save</button>\n</form>\n'
        f'<p><a href="/">Back to the list</a></p>\n</body></html>\n')
    return "".join(parts)


def record_values(c: dict) -> dict:
    return {"name": c["name"], "email": c["email"], "phone": c["phone"],
            "credit_limit": str(c["credit_limit"]), "active": c["active"], "notes": c["notes"]}


def parse_id(text: str) -> int | None:
    if text.isascii() and text.isdigit():
        cid = int(text)
        if cid in customers:
            return cid
    return None


class Handler(BaseHTTPRequestHandler):
    # http.server sends the header block and the body in two socket writes. Without TCP_NODELAY
    # the second small write waits on the peer's delayed ACK (about 40 ms per connection on macOS).
    disable_nagle_algorithm = True

    def do_GET(self) -> None:
        # The raw request target: http.server collapses a leading "//" in self.path (Python >= 3.12),
        # and urllib's urlsplit would read "//x" as a host name; the contract matches paths exactly.
        path, _, qs = self.requestline.split(" ")[1].partition("?")
        segs = path.split("/")
        if path == "/":
            query = dict(parse_qsl(qs, keep_blank_values=True))  # blank page= must 404, last key wins
            pages = (len(ids) + PAGE_SIZE - 1) // PAGE_SIZE
            p = query.get("page", "1")
            if p.isascii() and p.isdigit() and 1 <= int(p) <= pages:
                return self.html(200, list_page(int(p), pages))
        elif len(segs) == 4 and segs[1] == "customers" and segs[3] == "edit":
            cid = parse_id(segs[2])
            if cid is not None:
                with lock:
                    c = customers[cid]
                saved = dict(parse_qsl(qs, keep_blank_values=True)).get("saved") == "1"
                return self.html(200, edit_page(cid, record_values(c), saved=saved))
        elif path == "/shutdown":
            self.reply(200, "text/plain", b"bye")
            threading.Thread(target=self.server.shutdown).start()
            return
        self.reply(404, "text/plain", b"Not Found")

    def __getattr__(self, name: str):
        # http.server answers a method without a do_<METHOD> handler with 501; the contract says
        # every other method (DELETE, PUT, ...) is 404, so supply that handler instead.
        if name.startswith("do_"):
            def not_found() -> None:
                self.rfile.read(int(self.headers.get("Content-Length", "0")))
                self.reply(404, "text/plain", b"Not Found")
            return not_found
        raise AttributeError(name)

    def do_POST(self) -> None:
        segs = self.path.split("/")
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        cid = parse_id(segs[2]) if len(segs) == 3 and segs[1] == "customers" else None
        if cid is None:
            return self.reply(404, "text/plain", b"Not Found")
        form = dict(parse_qsl(body.decode("ascii"), keep_blank_values=True, encoding="utf-8"))
        v = {k: form.get(k, "") for k in ("name", "email", "phone", "credit_limit", "notes")}
        v["active"] = "active" in form
        errors = validate(v["name"], v["email"], v["credit_limit"])
        if errors:
            return self.html(422, edit_page(cid, v, errors=errors))
        record = {"id": cid, "name": v["name"], "email": v["email"], "phone": v["phone"],
                  "credit_limit": int(v["credit_limit"]), "active": v["active"], "notes": v["notes"]}
        with lock:
            customers[cid] = record
        self.send_response(303)
        self.send_header("Location", f"/customers/{cid}/edit?saved=1")
        self.send_header("Content-Length", "0")
        self.send_header("Connection", "close")
        self.end_headers()

    def html(self, status: int, text: str) -> None:
        self.reply(status, "text/html; charset=utf-8", text.encode("utf-8"))

    def reply(self, status: int, ctype: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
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
    port, path = int(sys.argv[1]), sys.argv[2]
    with open(path, encoding="utf-8") as f:
        for c in json.load(f)["customers"]:
            customers[c["id"]] = c
    ids.extend(sorted(customers))
    server = Server(("127.0.0.1", port), Handler)
    server.serve_forever(poll_interval=0.05)
    server.server_close()


if __name__ == "__main__":
    main()
