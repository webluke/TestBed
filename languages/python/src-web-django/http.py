"""Task: http - the minimal HTTP server, as a Django app served by waitress.

Third-party variant web-django: Django configured in this file (settings.configure: no database,
no installed apps, CommonMiddleware only, which also sets Content-Length) as a WSGI application
on waitress, a pure-Python WSGI server with 4 worker threads (its default). gunicorn is the usual
Django server on Linux but does not run on Windows; waitress runs on all three machines.

The URLconf is this module (ROOT_URLCONF = __name__). Unknown paths go through handler404; a view
answers any other method with Http404 too, as the contract wants 404, not 405. waitress collapses
extra leading slashes before Django sees the path, so a small middleware checks the raw request
target ("//" is 404). /json is JsonResponse with separators (",", ":"): the task's exact bytes.
/shutdown returns a response whose close(), called by waitress after the body is written, asks
the server's I/O thread to close the listening socket; the loop ends once the last connection is
flushed and closed, the worker threads are joined, and the process exits with 0.
"""
import sys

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


def get_only(view):
    def wrapper(request, *args):
        if request.method != "GET":
            raise Http404
        return view(request, *args)
    return wrapper


@get_only
def hello(request) -> HttpResponse:
    return text("Hello, World!")


@get_only
def numbers(request) -> JsonResponse:
    n = int(request.GET.get("n", "0"))
    return JsonResponse({"n": n, "sum": sum(i * i for i in range(n)),
                         "items": [{"id": i, "sq": i * i} for i in range(n)]},
                        json_dumps_params={"separators": (",", ":")})


class Bye(HttpResponse):
    def close(self) -> None:
        super().close()
        server.trigger.pull_trigger(server.close)


@get_only
def shutdown(request) -> HttpResponse:
    return Bye("bye", content_type="text/plain; charset=utf-8")


def handler404(request, exception) -> HttpResponse:
    return text("Not Found", 404)


urlpatterns = [path("", hello), path("json", numbers), path("shutdown", shutdown)]


def main() -> None:
    global server
    server = create_server(get_wsgi_application(), host="127.0.0.1", port=int(sys.argv[1]), backlog=128)
    server.run()
    server.task_dispatcher.shutdown()


if __name__ == "__main__":
    main()
