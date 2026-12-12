"""Task: biz-web - server-rendered customer records web app, as a Django app with Django templates.

Third-party variant web-django: Django configured in this file as a WSGI application on waitress
with 4 worker threads; see http.py for the settings, the raw-path middleware and the shutdown.
Pages are rendered by the Django template language (a standalone Engine, autoescape on: & < > "
and ' are escaped). Form bodies are parsed by Django (request.POST, UTF-8); QueryDict.get returns
the last value of a repeated key, as the contract says. A lock guards the records, because the
worker threads run requests in parallel. A save replaces the whole record.
"""
import json
import sys
import threading

import django
from django.conf import settings
from django.http import Http404, HttpResponse
from django.template import Context, Engine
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


PAGE_SIZE = 50
FIELDS = ("name", "email", "phone", "credit_limit", "notes")
MESSAGES = {
    "name": "Name must be 1 to 100 characters.",
    "email": "Email must look like name@example.com.",
    "credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
}

engine = Engine(autoescape=True)
list_template = engine.from_string("""<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head><body>
<h1>Customers</h1>
<table data-page="{{ page }}" data-pages="{{ pages }}" data-total="{{ total }}">
<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
{% for c in rows %}<tr data-id="{{ c.id }}"><td data-field="name">{{ c.name }}</td><td data-field="email">{{ c.email }}</td><td data-field="credit_limit">{{ c.credit_limit }}</td><td data-field="active">{% if c.active %}yes{% else %}no{% endif %}</td><td><a href="/customers/{{ c.id }}/edit">Edit</a></td></tr>
{% endfor %}</table>
<p>{% if prev %}<a href="/?page={{ prev }}">Previous</a> {% endif %}{% if next %}<a href="/?page={{ next }}">Next</a>{% endif %}</p>
</body></html>
""")
edit_template = engine.from_string("""<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Edit customer {{ id }}</title></head><body>
<h1>Customer {{ id }}</h1>
{% if saved %}<p data-saved="1">Saved</p>
{% endif %}{% if errors %}<ul data-errors="{{ errors|length }}">
{% for f, m in errors %}<li data-error="{{ f }}">{{ m }}</li>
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
""")

customers: dict[int, dict] = {}
ids: list[int] = []
lock = threading.Lock()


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
    raise Http404


def edit_page(status: int, cid: int, v: dict, saved: bool = False, errors: list[str] = ()) -> HttpResponse:
    body = edit_template.render(Context({"id": cid, "v": v, "saved": saved,
                                         "errors": [(f, MESSAGES[f]) for f in errors]}))
    return HttpResponse(body, status=status)


def list_page(request) -> HttpResponse:
    if request.method != "GET":
        raise Http404
    pages = (len(ids) + PAGE_SIZE - 1) // PAGE_SIZE
    p = request.GET.get("page", "1")
    if not (p.isascii() and p.isdigit() and 1 <= int(p) <= pages):
        raise Http404
    page = int(p)
    with lock:
        rows = [customers[i] for i in ids[(page - 1) * PAGE_SIZE:page * PAGE_SIZE]]
    body = list_template.render(Context({"page": page, "pages": pages, "total": len(ids), "rows": rows,
                                         "prev": page - 1 if page > 1 else None,
                                         "next": page + 1 if page < pages else None}))
    return HttpResponse(body)


def edit(request, cid: str) -> HttpResponse:
    if request.method != "GET":
        raise Http404
    with lock:
        c = customers[parse_id(cid)]
    v = dict(c, credit_limit=str(c["credit_limit"]))
    return edit_page(200, c["id"], v, saved=request.GET.get("saved") == "1")


def save(request, cid: str) -> HttpResponse:
    if request.method != "POST":
        raise Http404
    form = request.POST                               # read the body before deciding on 404
    key = parse_id(cid)
    v = {k: form.get(k, "") for k in FIELDS}
    v["active"] = "active" in form
    errors = validate(v["name"], v["email"], v["credit_limit"])
    if errors:
        return edit_page(422, key, v, errors=errors)
    with lock:
        customers[key] = dict(v, id=key, credit_limit=int(v["credit_limit"]))
    resp = HttpResponse(status=303)
    resp["Location"] = f"/customers/{key}/edit?saved=1"
    return resp


class Bye(HttpResponse):
    def close(self) -> None:
        super().close()
        server.trigger.pull_trigger(server.close)     # see http.py


def shutdown(request) -> HttpResponse:
    if request.method != "GET":
        raise Http404
    return Bye("bye", content_type="text/plain; charset=utf-8")


def handler404(request, exception) -> HttpResponse:
    # Unknown paths and ids, other methods: all "Not Found" in the contract.
    return text("Not Found", 404)


urlpatterns = [path("", list_page), path("customers/<str:cid>/edit", edit),
               path("customers/<str:cid>", save), path("shutdown", shutdown)]


def main() -> None:
    global server
    port, data = int(sys.argv[1]), sys.argv[2]
    with open(data, encoding="utf-8") as f:
        for c in json.load(f)["customers"]:
            customers[c["id"]] = c
    ids.extend(sorted(customers))
    server = create_server(get_wsgi_application(), host="127.0.0.1", port=port, backlog=128)
    server.run()
    server.task_dispatcher.shutdown()


if __name__ == "__main__":
    main()
