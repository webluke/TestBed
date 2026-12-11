# Task: orders-api - JSON REST service for orders with a status workflow and an append-only
# journal that is replayed on start-up.
#
# Approach: base R has no HTTP server (httpuv/plumber are CRAN packages), so HTTP/1.1 is written
# by hand on base R's TCP sockets, as in the http task: serverSocket() listens, socketAccept()
# takes one connection at a time (the driver sends one request per connection with
# "Connection: close"). Serving requests one after another makes ids dense and the journal order
# the order of the changes without any locking.
#
# JSON: base R has none (jsonlite is CRAN). A small parser (one PCRE gregexpr() tokeniser plus a
# recursive descent over the tokens) keeps the text of every number as an attribute, so
# "integer" can be checked exactly as the spec words it: a JSON number without fraction or
# exponent (2.0 and 2e0 are not integers; true is a logical, "2" a string). Responses and journal
# lines are built as strings in the spec's field order; every string written is a validated SKU
# or a known status, so nothing needs escaping. The journal is one file connection opened for
# appending; each line is written with writeBin() and flush()ed (to the OS, no fsync).
#
# Notes: serverSocket() binds all interfaces (base R has no address parameter); the harness
# connects to 127.0.0.1.

args <- commandArgs(trailingOnly = TRUE)
port <- as.integer(args[1])
customers_path <- args[2]
journal_path <- args[3]
STATUSES <- c("new", "paid", "shipped", "cancelled")
TRANSITIONS <- c("new paid", "paid shipped", "new cancelled")

# ---- JSON: numbers keep their text (attribute "text"); objects are named lists, arrays unnamed
#      lists, true/false logicals, null NULL.
TOKEN_RE <- paste0('"(?:[^"\\\\\\x00-\\x1f]++|\\\\.)*+"',
                   '|-?(?:0|[1-9][0-9]*+)(?:\\.[0-9]++)?(?:[eE][-+]?[0-9]++)?',
                   '|true|false|null|[{}\\[\\]:,]|[^ \\t\\r\\n]')
ESCAPES <- c('\\"' = '"', "\\/" = "/", "\\b" = "\b", "\\f" = "\f", "\\n" = "\n", "\\r" = "\r", "\\t" = "\t")

unescape <- function(s) {                     # JSON escapes of strings that contain a backslash
  s <- gsub("\\\\", "\001", s, fixed = TRUE)  # park \\ (a raw control character can't occur)
  for (e in names(ESCAPES)) s <- gsub(e, ESCAPES[[e]], s, fixed = TRUE)
  if (any(grepl("\\\\([^u]|$)", s, perl = TRUE))) stop("invalid escape")
  u <- grepl("\\u", s, fixed = TRUE)
  if (any(u)) {
    re <- "\\\\u[dD][89abAB][0-9a-fA-F]{2}\\\\u[dD][c-fC-F][0-9a-fA-F]{2}|\\\\u[0-9a-fA-F]{4}"
    m <- gregexpr(re, s[u], perl = TRUE)
    pieces <- regmatches(s[u], m)
    p <- unlist(pieces)
    cp <- strtoi(substr(p, 3L, 6L), 16L)
    pair <- nchar(p) == 12L
    cp[pair] <- 0x10000 + (cp[pair] - 0xD800) * 1024 + (strtoi(substr(p[pair], 9L, 12L), 16L) - 0xDC00)
    cp[cp >= 0xD800 & cp <= 0xDFFF] <- 0xFFFD
    su <- s[u]
    regmatches(su, m) <- relist(intToUtf8(cp, multiple = TRUE), pieces)
    s[u] <- su
  }
  gsub("\001", "\\", s, fixed = TRUE)
}

json_parse <- function(text) {
  Encoding(text) <- "UTF-8"
  if (!validUTF8(text)) stop("not UTF-8")
  # useBytes: on a UTF-8 string R turns every match offset into a character offset by counting
  # from the start, which is quadratic (14 s for 2,000 customers); tokens are ASCII-delimited
  tok <- regmatches(text, gregexpr(TOKEN_RE, text, perl = TRUE, useBytes = TRUE))[[1]]
  Encoding(tok) <- "UTF-8"
  first <- substr(tok, 1, 1)
  str <- first == '"'
  val <- vector("list", length(tok))
  s <- substr(tok[str], 2, nchar(tok[str]) - 1)
  esc <- grepl("\\", s, fixed = TRUE)
  if (any(esc)) s[esc] <- unescape(s[esc])
  Encoding(s) <- "UTF-8"
  val[str] <- as.list(s)
  i <- 1L
  value <- function() {
    if (i > length(tok)) stop("unexpected end")
    t <- tok[i]; f <- first[i]; i <<- i + 1L
    if (f == '"') return(val[[i - 1L]])
    if (f == "{") {
      out <- setNames(list(), character(0))
      if (tok[i] == "}") { i <<- i + 1L; return(out) }
      repeat {
        if (first[i] != '"' || tok[i + 1L] != ":") stop("expected key")
        key <- val[[i]]; i <<- i + 2L
        v <- value()
        out[key] <- list(v)                   # a repeated key: the last value wins
        sep <- tok[i]; i <<- i + 1L
        if (sep == "}") return(out)
        if (sep != ",") stop("expected , or }")
      }
    }
    if (f == "[") {
      out <- list()
      if (tok[i] == "]") { i <<- i + 1L; return(out) }
      repeat {
        out[length(out) + 1L] <- list(value())
        sep <- tok[i]; i <<- i + 1L
        if (sep == "]") return(out)
        if (sep != ",") stop("expected , or ]")
      }
    }
    if (t == "true") return(TRUE)
    if (t == "false") return(FALSE)
    if (t == "null") return(NULL)
    if (grepl("^-?[0-9]", t)) return(structure(as.numeric(t), text = t))
    stop("unexpected token ", t)
  }
  v <- value()
  if (i <= length(tok)) stop("trailing data")
  v
}

int_text <- function(v) {                     # the text of a JSON integer, or NULL
  t <- attr(v, "text")
  if (is.double(v) && !is.null(t) && grepl("^-?[0-9]+$", t)) t else NULL
}
is_object <- function(v) is.list(v) && !is.null(names(v))
is_array <- function(v) is.list(v) && is.null(names(v))
is_string <- function(v) is.character(v) && length(v) == 1

# ---- State. An order: list(id, customer_id (text), status, skus, qtys, total).
customer_ids <- vapply(json_parse(readChar(customers_path, file.size(customers_path), useBytes = TRUE))$customers,
                       function(r) as.numeric(int_text(r[["id"]])), 0)
orders <- list()
by_customer <- new.env(hash = TRUE)            # customer id text -> order ids, ascending
next_id <- 1

order_json <- function(o) {
  paste0('{"id":', o$id, ',"customer_id":', o$customer_id, ',"status":"', o$status, '","lines":[',
         paste0('{"sku":"', o$skus, '","qty":', o$qtys, "}", collapse = ","), '],"total_qty":', o$total, "}")
}

apply_create <- function(o) {
  orders[[o$id]] <<- o
  ids <- by_customer[[o$customer_id]]
  assign(o$customer_id, c(ids, o$id), envir = by_customer)
  next_id <<- max(next_id, o$id + 1)
}

# Replay the journal; a last line without "\n" is ignored.
if (file.exists(journal_path)) {
  text <- rawToChar(readBin(journal_path, "raw", file.size(journal_path)))
  lines <- strsplit(text, "\n", fixed = TRUE)[[1]]
  if (!endsWith(text, "\n")) lines <- lines[-length(lines)]
  for (line in lines) {
    e <- json_parse(line)
    if (e[["op"]] == "create") {
      o <- e[["order"]]
      apply_create(list(id = as.numeric(int_text(o[["id"]])), customer_id = int_text(o[["customer_id"]]),
                        status = o[["status"]],
                        skus = vapply(o[["lines"]], function(l) l[["sku"]], ""),
                        qtys = vapply(o[["lines"]], function(l) int_text(l[["qty"]]), ""),
                        total = int_text(o[["total_qty"]])))
    } else {
      orders[[as.numeric(int_text(e[["id"]]))]]$status <- e[["status"]]
    }
  }
}
journal <- file(journal_path, "ab")
write_journal <- function(line) {
  writeBin(charToRaw(paste0(line, "\n")), journal)
  flush(journal)                              # hand it to the OS before the response
}

# Returns list(status, code) for an error, or the validated request.
check_order <- function(body) {
  req <- tryCatch(json_parse(body), error = function(e) NULL)
  bad <- list(400, "bad_request")
  if (!is_object(req)) return(bad)
  cid <- int_text(req[["customer_id"]])
  lines <- req[["lines"]]
  if (is.null(cid) || !is_array(lines)) return(bad)
  for (l in lines) {
    if (!is_object(l) || !is_string(l[["sku"]]) || is.null(int_text(l[["qty"]]))) return(bad)
  }
  if (!grepl("^[1-9][0-9]*$", cid) || !(as.numeric(cid) %in% customer_ids)) return(list(422, "unknown_customer"))
  if (length(lines) < 1 || length(lines) > 50) return(list(422, "invalid_lines"))
  for (l in lines) {
    if (!grepl("^[A-Z]{3}-[0-9]{4}$", l[["sku"]], perl = TRUE)) return(list(422, "invalid_sku"))
    if (!grepl("^[1-9][0-9]{0,2}$", int_text(l[["qty"]]))) return(list(422, "invalid_qty"))
  }
  list(customer_id = cid, skus = vapply(lines, function(l) l[["sku"]], ""),
       qtys = vapply(lines, function(l) int_text(l[["qty"]]), ""))
}

# ---- HTTP.
# application/x-www-form-urlencoded (also query strings) -> named character vector; when a key
# repeats, the last value wins (lookups below take the last match).
parse_form <- function(text) {
  if (!nzchar(text)) return(character(0))
  pairs <- strsplit(text, "&", fixed = TRUE)[[1]]
  eq <- regexpr("=", pairs, fixed = TRUE)
  key <- ifelse(eq > 0, substr(pairs, 1, eq - 1), pairs)
  value <- ifelse(eq > 0, substring(pairs, eq + 1), "")
  decode <- function(x) {
    x <- vapply(gsub("+", " ", x, fixed = TRUE), utils::URLdecode, "", USE.NAMES = FALSE)
    Encoding(x) <- "UTF-8"
    bad <- !validUTF8(x)
    if (any(bad)) x[bad] <- iconv(x[bad], "UTF-8", "UTF-8", sub = "�")
    x
  }
  setNames(decode(value), decode(key))
}
last_value <- function(form, key, default = NULL) {
  k <- which(names(form) == key)
  if (length(k)) form[[k[length(k)]]] else default
}

REASON <- c("200" = "OK", "201" = "Created", "400" = "Bad Request", "404" = "Not Found",
            "409" = "Conflict", "422" = "Unprocessable Entity")
respond <- function(con, status, type, body, location = NULL) {
  body <- charToRaw(enc2utf8(body))
  head <- paste0("HTTP/1.1 ", status, " ", REASON[[as.character(status)]], "\r\n",
                 "Content-Type: ", type, "\r\n",
                 if (!is.null(location)) paste0("Location: ", location, "\r\n"),
                 "Content-Length: ", length(body), "\r\nConnection: close\r\n\r\n")
  writeBin(c(charToRaw(head), body), con)
  flush(con)
  TRUE                                        # handle() returns this: keep serving
}
json_reply <- function(con, status, text, location = NULL) respond(con, status, "application/json", text, location)
error_reply <- function(con, status, code) json_reply(con, status, paste0('{"error":"', code, '"}'))
path_id <- function(text) if (grepl("^[0-9]+$", text)) as.numeric(text) else NA

# Serves one connection; returns FALSE after /shutdown.
handle <- function(con) {
  request <- readLines(con, n = 1, warn = FALSE)
  if (length(request) == 0) return(TRUE)      # connected and closed (readiness probe)
  len <- 0
  repeat {
    h <- readLines(con, n = 1, warn = FALSE)
    if (length(h) == 0 || h == "") break
    if (grepl("^content-length:", h, ignore.case = TRUE)) len <- as.numeric(sub("^[^:]*:[ \t]*", "", h))
  }
  body <- if (len > 0) rawToChar(readBin(con, "raw", len)) else ""
  parts <- strsplit(request, " ", fixed = TRUE)[[1]]
  method <- parts[1]
  target <- if (length(parts) >= 2) parts[2] else ""
  q <- regexpr("?", target, fixed = TRUE)
  path <- if (q > 0) substr(target, 1, q - 1) else target
  query <- if (q > 0) substring(target, q + 1) else ""

  if (method == "GET") {
    if (path == "/shutdown") {
      respond(con, 200, "text/plain", "bye")
      return(FALSE)
    }
    if (grepl("^/orders/[^/]*$", path)) {
      id <- path_id(sub("^/orders/", "", path))
      if (!is.na(id) && id >= 1 && id <= length(orders)) return(json_reply(con, 200, order_json(orders[[id]])))
      return(error_reply(con, 404, "not_found"))
    }
    if (grepl("^/customers/[^/]*/orders$", path)) {
      cid <- path_id(sub("^/customers/([^/]*)/orders$", "\\1", path))
      if (is.na(cid) || !(cid %in% customer_ids)) return(error_reply(con, 404, "not_found"))
      limit <- last_value(parse_form(query), "limit", "10")
      if (!grepl("^[0-9]+$", limit) || as.numeric(limit) < 1 || as.numeric(limit) > 100) {
        return(error_reply(con, 400, "bad_request"))
      }
      ids <- rev(by_customer[[sprintf("%.0f", cid)]])
      ids <- ids[seq_len(min(length(ids), as.numeric(limit)))]
      return(json_reply(con, 200, paste0('{"customer_id":', sprintf("%.0f", cid), ',"orders":[',
                                         paste(vapply(orders[ids], order_json, ""), collapse = ","), "]}")))
    }
  } else if (method == "POST" && path == "/orders") {
    req <- check_order(body)
    if (is.null(req$customer_id)) return(error_reply(con, req[[1]], req[[2]]))
    o <- list(id = next_id, customer_id = req$customer_id, status = "new", skus = req$skus, qtys = req$qtys,
              total = sprintf("%.0f", sum(as.numeric(req$qtys))))
    apply_create(o)
    text <- order_json(o)
    write_journal(paste0('{"op":"create","order":', text, "}"))
    return(json_reply(con, 201, text, location = paste0("/orders/", o$id)))
  } else if (method == "PATCH" && grepl("^/orders/[^/]*$", path)) {
    id <- path_id(sub("^/orders/", "", path))
    if (is.na(id) || id < 1 || id > length(orders)) return(error_reply(con, 404, "not_found"))
    req <- tryCatch(json_parse(body), error = function(e) NULL)
    status <- if (is_object(req)) req[["status"]] else NULL
    if (!is_string(status) || !(status %in% STATUSES)) return(error_reply(con, 400, "bad_request"))
    if (!(paste(orders[[id]]$status, status) %in% TRANSITIONS)) return(error_reply(con, 409, "invalid_transition"))
    orders[[id]]$status <<- status
    write_journal(paste0('{"op":"status","id":', id, ',"status":"', status, '"}'))
    return(json_reply(con, 200, order_json(orders[[id]])))
  }
  error_reply(con, 404, "not_found")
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
close(journal)
