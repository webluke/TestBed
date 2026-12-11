"""Task: http - minimal HTTP server using the standard library's http.server.

One thread serves requests sequentially (HTTPServer.handle_request in a loop) until /shutdown.
BaseHTTPRequestHandler speaks HTTP/1.0 by default, so each connection is closed after the
response, which matches what the harness expects.
"""
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs

running = True


def json_body(n: int) -> bytes:
    items = ",".join(f'{{"id":{i},"sq":{i * i}}}' for i in range(n))
    total = sum(i * i for i in range(n))
    return f'{{"n":{n},"sum":{total},"items":[{items}]}}'.encode()


class Handler(BaseHTTPRequestHandler):
    # http.server sends the header block and the body in two socket writes. Without TCP_NODELAY
    # the second small write waits on the peer's delayed ACK (about 40 ms per connection on macOS).
    disable_nagle_algorithm = True

    def do_GET(self) -> None:
        global running
        # The raw request target: http.server collapses a leading "//" in self.path (Python >= 3.12),
        # and urllib's urlsplit would read "//x" as a host name; the contract matches paths exactly.
        path, _, qs = self.requestline.split(" ")[1].partition("?")
        if path == "/":
            self.reply(200, "text/plain", b"Hello, World!")
        elif path == "/json":
            n = int(parse_qs(qs).get("n", ["0"])[0])
            self.reply(200, "application/json", json_body(n))
        elif path == "/shutdown":
            self.reply(200, "text/plain", b"bye")
            running = False
        else:
            self.reply(404, "text/plain", b"Not Found")

    def reply(self, status: int, ctype: str, body: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args) -> None:   # keep stderr quiet
        pass


def main() -> None:
    server = HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler)
    while running:
        server.handle_request()
    server.server_close()


if __name__ == "__main__":
    main()
