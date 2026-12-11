"""Task: http - the minimal HTTP server, as a FastAPI app served by uvicorn.

Third-party variant web-fastapi: FastAPI routes, uvicorn's pure-Python HTTP/1.1 protocol (h11) on
one asyncio event loop. The handlers are `async def`, so they run on the loop with no thread pool.
JSONResponse serialises with separators (",", ":"), which is exactly the task's byte sequence.
The harness sends `Connection: close`; uvicorn honours it and closes after each response.
FastAPI's defaults that would change the contract are switched off: no redirect for a trailing
slash, and 404 is plain text instead of FastAPI's {"detail": ...} JSON.
"""
import sys

import uvicorn
from fastapi import FastAPI
from fastapi.responses import JSONResponse, PlainTextResponse
from starlette.background import BackgroundTask
from starlette.exceptions import HTTPException

app = FastAPI(redirect_slashes=False, openapi_url=None, docs_url=None, redoc_url=None)
server: uvicorn.Server
# The selector event loop on every OS. uvicorn's default on Windows is the Proactor loop, whose
# _call_connection_lost can raise on a connection the client reset (the harness closes with RST);
# it then skips Server._detach, and uvicorn's final server.wait_closed() never returns.
LOOP = "asyncio:SelectorEventLoop"


@app.get("/")
async def hello() -> PlainTextResponse:
    return PlainTextResponse("Hello, World!")


@app.get("/json")
async def numbers(n: int = 0) -> JSONResponse:
    return JSONResponse({"n": n, "sum": sum(i * i for i in range(n)),
                         "items": [{"id": i, "sq": i * i} for i in range(n)]})


@app.get("/shutdown")
async def shutdown() -> PlainTextResponse:
    # The background task runs after the response is sent; uvicorn then stops serving.
    return PlainTextResponse("bye", background=BackgroundTask(stop))


async def stop() -> None:
    server.should_exit = True


@app.exception_handler(HTTPException)
async def not_found(request, exc) -> PlainTextResponse:
    # Unknown paths (404) and other methods (405) are both "Not Found" in the contract.
    return PlainTextResponse("Not Found", status_code=404)


def main() -> None:
    global server
    config = uvicorn.Config(app, host="127.0.0.1", port=int(sys.argv[1]), http="h11", loop=LOOP,
                            ws="none", lifespan="off", log_level="warning", access_log=False)
    server = uvicorn.Server(config)
    server.run()


if __name__ == "__main__":
    main()
