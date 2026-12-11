# Task: orders-api - JSON REST service for orders with a status workflow and an append-only
# journal that is replayed on start-up.
#
# Third-party variant "web-plumber": plumber 1.3.3 (CRAN) on httpuv, bound to 127.0.0.1, instead
# of the standard-library row's HTTP/1.1 by hand on serverSocket(). Routes are registered with
# the programmatic router (pr() |> pr_get() / pr_post() / pr_patch()); every handler returns the
# response object, so plumber's serializers are skipped and the bodies are the exact text built
# here. Anything without a route goes to the 404 handler, plumber's 405 answer is turned off
# (any other method is 404 not_found), and no body parser runs (the handlers read req$bodyRaw).
# All handlers run on R's one thread, one request at a time, so ids are dense and the journal
# order is the order of the changes without any locking.
#
# JSON: the stdlib row's parser is kept, because it keeps the text of every number, so "integer"
# can be checked exactly as the spec words it (2.0 and 2e0 are not integers); jsonlite (which
# plumber depends on) reads 2 and 2.0 as the same double. The journal is one file connection
# opened for appending; each line is written with writeBin() and flush()ed (to the OS, no fsync)
# before the response is returned.
suppressPackageStartupMessages(library(plumber))
options(plumber.methodNotAllowed = FALSE)
# No body parser: an empty parser set makes plumber skip body parsing. (The registered "none"
# parser cannot be used: plumber 1.3.3 gives it the content-type regex "*", which stringi
# rejects, so every request with a body would fail with 500.)
NO_PARSERS <- structure(list(), class = c("plumber_parsed_parsers", "list"))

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

reply <- function(res, status, type, body, location = NULL) {
  res$status <- status
  res$setHeader("Content-Type", type)
  if (!is.null(location)) res$setHeader("Location", location)
  res$body <- charToRaw(enc2utf8(body))
  res
}
json_reply <- function(res, status, text, location = NULL) reply(res, status, "application/json", text, location)
error_reply <- function(res, status, code) json_reply(res, status, paste0('{"error":"', code, '"}'))
path_id <- function(text) if (grepl("^[0-9]+$", text)) as.numeric(text) else NA
path_segment <- function(req, re) sub(re, "\\1", req$PATH_INFO)
body_text <- function(req) {
  if (!length(req$bodyRaw)) return("")
  tryCatch(rawToChar(req$bodyRaw), error = function(e) "\001")   # a NUL byte: not JSON
}

pr() |>
  pr_set_parsers(NO_PARSERS) |>
  pr_set_404(function(req, res) error_reply(res, 404, "not_found")) |>
  pr_get("/shutdown", function(req, res) {
    later::later(httpuv::interrupt, 0.2)     # stopServer() would cancel a write still pending
    close(journal)
    reply(res, 200, "text/plain", "bye")
  }) |>
  pr_get("/orders/<id>", function(req, res) {
    id <- path_id(path_segment(req, "^/orders/([^/]*)$"))
    if (!is.na(id) && id >= 1 && id <= length(orders)) return(json_reply(res, 200, order_json(orders[[id]])))
    error_reply(res, 404, "not_found")
  }) |>
  pr_get("/customers/<cid>/orders", function(req, res) {
    cid <- path_id(path_segment(req, "^/customers/([^/]*)/orders$"))
    if (is.na(cid) || !(cid %in% customer_ids)) return(error_reply(res, 404, "not_found"))
    limit <- last_value(parse_form(sub("^\\?", "", req$QUERY_STRING)), "limit", "10")
    if (!grepl("^[0-9]+$", limit) || as.numeric(limit) < 1 || as.numeric(limit) > 100) {
      return(error_reply(res, 400, "bad_request"))
    }
    ids <- rev(by_customer[[sprintf("%.0f", cid)]])
    ids <- ids[seq_len(min(length(ids), as.numeric(limit)))]
    json_reply(res, 200, paste0('{"customer_id":', sprintf("%.0f", cid), ',"orders":[',
                                paste(vapply(orders[ids], order_json, ""), collapse = ","), "]}"))
  }) |>
  pr_post("/orders", function(req, res) {
    r <- check_order(body_text(req))
    if (is.null(r$customer_id)) return(error_reply(res, r[[1]], r[[2]]))
    o <- list(id = next_id, customer_id = r$customer_id, status = "new", skus = r$skus, qtys = r$qtys,
              total = sprintf("%.0f", sum(as.numeric(r$qtys))))
    apply_create(o)
    text <- order_json(o)
    write_journal(paste0('{"op":"create","order":', text, "}"))
    json_reply(res, 201, text, location = paste0("/orders/", o$id))
  }) |>
  pr_handle("PATCH", "/orders/<id>", function(req, res) {
    id <- path_id(path_segment(req, "^/orders/([^/]*)$"))
    if (is.na(id) || id < 1 || id > length(orders)) return(error_reply(res, 404, "not_found"))
    r <- tryCatch(json_parse(body_text(req)), error = function(e) NULL)
    status <- if (is_object(r)) r[["status"]] else NULL
    if (!is_string(status) || !(status %in% STATUSES)) return(error_reply(res, 400, "bad_request"))
    if (!(paste(orders[[id]]$status, status) %in% TRANSITIONS)) return(error_reply(res, 409, "invalid_transition"))
    orders[[id]]$status <<- status
    write_journal(paste0('{"op":"status","id":', id, ',"status":"', status, '"}'))
    json_reply(res, 200, order_json(orders[[id]]))
  }) |>
  pr_run(host = "127.0.0.1", port = port, docs = FALSE, quiet = TRUE)
quit(save = "no", status = 0)
