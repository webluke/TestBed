"""Task: http - the minimal HTTP server, as a Flask app served by waitress.

Third-party variant web-flask: Flask routes (Werkzeug underneath) behind waitress, a pure-Python
WSGI server (one asyncore I/O thread plus a pool of 4 worker threads, its default). gunicorn is
the usual Flask server on Linux but does not run on Windows; waitress is on Flask's deployment
list and runs on all three machines.

Flask's jsonify adds a trailing newline, so /json writes json.dumps with separators (",", ":")
instead: the task's exact byte sequence. Werkzeug's slash merging is off (`//` is not `/`) and
405 (wrong method) is answered like 404, as the contract says. /shutdown stops the server from
the response's close hook, which waitress calls once the body is written: the hook asks the I/O
thread to close the listening socket, the loop ends when the last connection has been flushed and
closed, and the worker threads are joined before the process exits with 0.
"""
import json
import sys

from flask import Flask, Response, abort, request
from waitress.server import create_server

app = Flask(__name__)
app.url_map.merge_slashes = False
server = None



@app.before_request
def exact_path() -> None:
    # waitress and Werkzeug both collapse extra leading slashes ("//" would route as "/"); the
    # contract matches paths exactly, so a raw request target that starts with "//" is 404.
    if request.environ.get("REQUEST_URI", "").startswith("//"):
        abort(404)

@app.get("/")
def hello() -> Response:
    return Response("Hello, World!", mimetype="text/plain")


@app.get("/json")
def numbers() -> Response:
    n = int(request.args.get("n", "0"))
    body = json.dumps({"n": n, "sum": sum(i * i for i in range(n)),
                       "items": [{"id": i, "sq": i * i} for i in range(n)]}, separators=(",", ":"))
    return Response(body, mimetype="application/json")


@app.get("/shutdown")
def shutdown() -> Response:
    resp = Response("bye", mimetype="text/plain")
    resp.call_on_close(lambda: server.trigger.pull_trigger(server.close))
    return resp


@app.errorhandler(404)
@app.errorhandler(405)
def not_found(_e) -> Response:
    return Response("Not Found", status=404, mimetype="text/plain")


def main() -> None:
    global server
    server = create_server(app, host="127.0.0.1", port=int(sys.argv[1]), backlog=128)
    server.run()
    server.task_dispatcher.shutdown()


if __name__ == "__main__":
    main()
