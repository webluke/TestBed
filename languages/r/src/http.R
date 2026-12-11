# Task: http - minimal HTTP/1.1 server on base R sockets.
#
# Base R has no HTTP server (the httpuv/Rserve packages are third-party, and the internal
# help server is undocumented), so this uses the raw TCP sockets that base R provides since
# 4.0: serverSocket() to listen and socketAccept() to take one connection at a time.
# Each connection is served sequentially: read the request line, read header lines until
# the empty line, send the response with Content-Length and "Connection: close", close.
#
# Notes:
#   * serverSocket(port) takes no address argument and binds to all interfaces
#     (INADDR_ANY); base R cannot restrict it to 127.0.0.1. The harness connects to
#     127.0.0.1, which works either way.
#   * The harness's readiness probe connects and closes without sending anything;
#     readLines() then returns character(0), and the connection is just closed.
#   * Responses are written as raw bytes so no text-mode newline translation can occur.

port <- as.integer(commandArgs(trailingOnly = TRUE)[1])

json_body <- function(n) {
  i <- seq_len(n) - 1                      # 0 .. n-1 (empty when n = 0)
  items <- paste0('{"id":', i, ',"sq":', sprintf("%.0f", i * i), "}",
                  collapse = ",", recycle0 = TRUE)       # n = 0 gives ""
  sprintf('{"n":%d,"sum":%.0f,"items":[%s]}', n, sum(i * i), items)
}

respond <- function(con, status, ctype, body) {
  body_raw <- charToRaw(body)
  reason <- if (status == 200) "OK" else "Not Found"
  head <- sprintf(
    "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n",
    status, reason, ctype, length(body_raw))
  writeBin(c(charToRaw(head), body_raw), con)
  flush(con)
}

# Returns FALSE when the server should stop.
handle <- function(con) {
  request <- readLines(con, n = 1, warn = FALSE)
  if (length(request) == 0) return(TRUE)   # empty connection (readiness probe)
  repeat {                                 # skip headers up to the blank line
    line <- readLines(con, n = 1, warn = FALSE)
    if (length(line) == 0 || line == "") break
  }

  target <- strsplit(request, " ", fixed = TRUE)[[1]][2]
  path <- sub("\\?.*$", "", target)
  query <- if (grepl("?", target, fixed = TRUE)) sub("^[^?]*\\?", "", target) else ""

  if (path == "/") {
    respond(con, 200, "text/plain", "Hello, World!")
  } else if (path == "/json") {
    m <- regmatches(query, regexec("(^|&)n=([0-9]+)", query))[[1]]
    n <- if (length(m) > 0) as.integer(m[3]) else 0L
    respond(con, 200, "application/json", json_body(n))
  } else if (path == "/shutdown") {
    respond(con, 200, "text/plain", "bye")
    return(FALSE)
  } else {
    respond(con, 404, "text/plain", "Not Found")
  }
  TRUE
}

server <- serverSocket(port)
running <- TRUE
while (running) {
  con <- socketAccept(server, blocking = TRUE, open = "r+b")
  running <- tryCatch(handle(con), error = function(e) {
    message("request failed: ", conditionMessage(e))
    TRUE
  })
  close(con)
}
close(server)
