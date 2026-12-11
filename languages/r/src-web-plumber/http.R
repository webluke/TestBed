# Task: http - minimal HTTP server.
#
# Third-party variant "web-plumber": plumber 1.3.3 (CRAN) on httpuv, bound to 127.0.0.1 (the
# standard-library row's serverSocket() cannot restrict the address). Routes are registered with
# the programmatic router (pr() |> pr_get()); every handler returns the response object itself,
# which makes plumber skip its serializers, so the body and the exact Content-Type are the
# handler's own (plumber's text serializer would add "; charset=UTF-8"). httpuv adds
# Content-Length. Anything that matches no route goes to the 404 handler; plumber's 405 answer
# for a known path with another method is turned off (option plumber.methodNotAllowed), and no
# body parser runs. /shutdown answers "bye" and stops httpuv's loop 0.2 s later from a later()
# callback (httpuv writes the response on its own thread after the handler returns, and has no
# "written" callback; stopping the server at once closes the connection with the write still
# queued, which the harness saw as a missing body); the script then quits with status 0.
suppressPackageStartupMessages(library(plumber))
options(plumber.methodNotAllowed = FALSE)
# No body parser: an empty parser set makes plumber skip body parsing. (The registered "none"
# parser cannot be used: plumber 1.3.3 gives it the content-type regex "*", which stringi
# rejects, so every request with a body would fail with 500.)
NO_PARSERS <- structure(list(), class = c("plumber_parsed_parsers", "list"))

port <- as.integer(commandArgs(trailingOnly = TRUE)[1])

json_body <- function(n) {
  i <- seq_len(n) - 1                      # 0 .. n-1 (empty when n = 0)
  items <- paste0('{"id":', i, ',"sq":', sprintf("%.0f", i * i), "}",
                  collapse = ",", recycle0 = TRUE)       # n = 0 gives ""
  sprintf('{"n":%d,"sum":%.0f,"items":[%s]}', n, sum(i * i), items)
}

reply <- function(res, status, type, body) {
  res$status <- status
  res$setHeader("Content-Type", type)
  res$body <- body
  res
}

pr() |>
  pr_set_parsers(NO_PARSERS) |>
  pr_set_404(function(req, res) reply(res, 404, "text/plain", "Not Found")) |>
  pr_get("/", function(req, res) reply(res, 200, "text/plain", "Hello, World!")) |>
  pr_get("/json", function(req, res) {
    m <- regmatches(req$QUERY_STRING, regexec("[?&]n=([0-9]+)", req$QUERY_STRING))[[1]]
    n <- if (length(m) > 0) as.integer(m[2]) else 0L
    reply(res, 200, "application/json", json_body(n))
  }) |>
  pr_get("/shutdown", function(req, res) {
    later::later(httpuv::interrupt, 0.2)     # stopServer() would cancel a write still pending
    reply(res, 200, "text/plain", "bye")
  }) |>
  pr_run(host = "127.0.0.1", port = port, docs = FALSE, quiet = TRUE)
quit(save = "no", status = 0)
