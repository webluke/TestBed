# Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
# urlencoded posts, 303 after a save, 422 with errors).
#
# Third-party variant "web-plumber": plumber 1.3.3 (CRAN) on httpuv, bound to 127.0.0.1, instead
# of the standard-library row's HTTP/1.1 by hand on serverSocket(). Routes are registered with
# the programmatic router (pr() |> pr_get() / pr_post()); plumber's dynamic path segments
# (<id>) match one non-empty segment and the handler still requires a decimal id that exists.
# Every handler returns the response object, so plumber's serializers are skipped and the pages
# are sent as the exact UTF-8 bytes built here; anything without a route goes to the 404
# handler, plumber's 405 answer is turned off (any other method is 404), and no body parser
# runs: the form body (req$bodyRaw) and the query string (req$QUERY_STRING) are decoded by the
# same code as the stdlib row, because the spec wants "the last value wins" for a repeated key.
# All handlers run on R's one thread, so the state needs no locking.
#
# JSON: the customers file is read with the stdlib row's vectorised parser (jsonlite would also
# do here, but keeping the parser keeps the start-up comparable to the stdlib row).
suppressPackageStartupMessages(library(plumber))
options(plumber.methodNotAllowed = FALSE)
# No body parser: an empty parser set makes plumber skip body parsing. (The registered "none"
# parser cannot be used: plumber 1.3.3 gives it the content-type regex "*", which stringi
# rejects, so every request with a body would fail with 500.)
NO_PARSERS <- structure(list(), class = c("plumber_parsed_parsers", "list"))

args <- commandArgs(trailingOnly = TRUE)
port <- as.integer(args[1])
PAGE_SIZE <- 50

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

recs <- json_parse(readChar(args[2], file.size(args[2]), useBytes = TRUE))$customers
ids <- vapply(recs, function(r) as.integer(r$id), 0L)
o <- order(ids)
recs <- recs[o]; ids <- ids[o]
field <- function(name) vapply(recs, function(r) r[[name]], "")
cust <- list(name = field("name"), email = field("email"), phone = field("phone"), notes = field("notes"),
             credit = vapply(recs, function(r) as.numeric(r$credit_limit), 0),
             active = vapply(recs, function(r) isTRUE(r$active), NA))
rm(recs)
n_cust <- length(ids)
pages <- ceiling(n_cust / PAGE_SIZE)

# ---- Pages.
MESSAGES <- c(name = "Name must be 1 to 100 characters.",
              email = "Email must look like name@example.com.",
              credit_limit = "Credit limit must be a whole number from 0 to 1000000.")

esc <- function(s) {
  s <- gsub("&", "&amp;", s, fixed = TRUE)
  s <- gsub("<", "&lt;", s, fixed = TRUE)
  s <- gsub(">", "&gt;", s, fixed = TRUE)
  s <- gsub('"', "&quot;", s, fixed = TRUE)
  gsub("'", "&#39;", s, fixed = TRUE)
}

# The shared rules of biz-desktop and biz-web; returns the failing fields in order.
validate <- function(name, email, credit) {
  errors <- character(0)
  len <- nchar(name, type = "chars")          # code points
  if (len < 1 || len > 100) errors <- c(errors, "name")
  at <- regexpr("@", email, fixed = TRUE)
  domain <- substring(email, at + 1)
  if (lengths(regmatches(email, gregexpr("@", email, fixed = TRUE))) != 1 || at < 2 ||
      !grepl(".", substr(domain, 2, nchar(domain) - 1), fixed = TRUE)) errors <- c(errors, "email")
  if (!grepl("^[0-9]{1,7}$", credit) || as.numeric(credit) > 1000000) errors <- c(errors, "credit_limit")
  errors
}

list_page <- function(page) {
  k <- seq((page - 1) * PAGE_SIZE + 1, min(page * PAGE_SIZE, n_cust))
  rows <- paste0('<tr data-id="', ids[k], '"><td data-field="name">', esc(cust$name[k]), "</td>",
                 '<td data-field="email">', esc(cust$email[k]), "</td>",
                 '<td data-field="credit_limit">', sprintf("%.0f", cust$credit[k]), "</td>",
                 '<td data-field="active">', ifelse(cust$active[k], "yes", "no"), "</td>",
                 '<td><a href="/customers/', ids[k], '/edit">Edit</a></td></tr>', collapse = "\n")
  nav <- c(if (page > 1) sprintf('<a href="/?page=%d">Previous</a>', page - 1),
           if (page < pages) sprintf('<a href="/?page=%d">Next</a>', page + 1))
  paste0('<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Customers</title></head><body>\n',
         "<h1>Customers</h1>\n",
         sprintf('<table data-page="%d" data-pages="%d" data-total="%d">\n', page, pages, n_cust),
         "<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n",
         rows, "\n</table>\n<p>", paste(nav, collapse = " "), "</p>\n</body></html>\n")
}

# v: the six form values (text, and a logical for active).
edit_page <- function(id, v, saved = FALSE, errors = character(0)) {
  paste0('<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Edit customer ', id, "</title></head><body>\n",
         "<h1>Customer ", id, "</h1>\n",
         if (saved) '<p data-saved="1">Saved</p>\n',
         if (length(errors)) paste0(sprintf('<ul data-errors="%d">\n', length(errors)),
                                    paste0('<li data-error="', errors, '">', MESSAGES[errors], "</li>", collapse = "\n"),
                                    "\n</ul>\n"),
         '<form method="post" action="/customers/', id, '">\n',
         '<label>Name <input type="text" name="name" value="', esc(v$name), '"></label><br>\n',
         '<label>Email <input type="text" name="email" value="', esc(v$email), '"></label><br>\n',
         '<label>Phone <input type="text" name="phone" value="', esc(v$phone), '"></label><br>\n',
         '<label>Credit limit <input type="text" name="credit_limit" value="', esc(v$credit_limit), '"></label><br>\n',
         '<label><input type="checkbox" name="active" value="1"', if (v$active) " checked", "> Active</label><br>\n",
         '<label>Notes <textarea name="notes">', esc(v$notes), "</textarea></label><br>\n",
         '<button type="submit">Save</button>\n</form>\n',
         '<p><a href="/">Back to the list</a></p>\n</body></html>\n')
}

record_values <- function(k) {
  list(name = cust$name[k], email = cust$email[k], phone = cust$phone[k],
       credit_limit = sprintf("%.0f", cust$credit[k]), active = cust$active[k], notes = cust$notes[k])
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
  if (!is.null(type)) res$setHeader("Content-Type", type)
  if (!is.null(location)) res$setHeader("Location", location)
  res$body <- charToRaw(enc2utf8(body))
  res
}
html <- function(res, status, text) reply(res, status, "text/html; charset=utf-8", text)
not_found <- function(res) reply(res, 404, "text/plain", "Not Found")
query_form <- function(req) parse_form(sub("^\\?", "", req$QUERY_STRING))

customer_index <- function(text) {            # a decimal id in the path, if that customer exists
  if (!grepl("^[0-9]+$", text)) return(NA_integer_)
  match(as.numeric(text), ids)
}
path_segment <- function(req, re) sub(re, "\\1", req$PATH_INFO)

pr() |>
  pr_set_parsers(NO_PARSERS) |>
  pr_set_404(function(req, res) not_found(res)) |>
  pr_get("/", function(req, res) {
    page <- last_value(query_form(req), "page", "1")
    if (!grepl("^[0-9]+$", page) || as.numeric(page) < 1 || as.numeric(page) > pages) return(not_found(res))
    html(res, 200, list_page(as.numeric(page)))
  }) |>
  pr_get("/customers/<id>/edit", function(req, res) {
    k <- customer_index(path_segment(req, "^/customers/([^/]*)/edit$"))
    if (is.na(k)) return(not_found(res))
    saved <- identical(last_value(query_form(req), "saved", ""), "1")
    html(res, 200, edit_page(ids[k], record_values(k), saved = saved))
  }) |>
  pr_post("/customers/<id>", function(req, res) {
    k <- customer_index(path_segment(req, "^/customers/([^/]*)$"))
    if (is.na(k)) return(not_found(res))
    body <- if (length(req$bodyRaw)) rawToChar(req$bodyRaw) else ""
    form <- parse_form(body)
    v <- lapply(c(name = "name", email = "email", phone = "phone", credit_limit = "credit_limit",
                  notes = "notes"), function(key) last_value(form, key, ""))
    v$active <- "active" %in% names(form)
    errors <- validate(v$name, v$email, v$credit_limit)
    if (length(errors)) return(html(res, 422, edit_page(ids[k], v, errors = errors)))
    cust$name[k] <<- v$name; cust$email[k] <<- v$email; cust$phone[k] <<- v$phone
    cust$credit[k] <<- as.numeric(v$credit_limit); cust$active[k] <<- v$active; cust$notes[k] <<- v$notes
    reply(res, 303, NULL, "", location = sprintf("/customers/%d/edit?saved=1", ids[k]))
  }) |>
  pr_get("/shutdown", function(req, res) {
    later::later(httpuv::interrupt, 0.2)     # stopServer() would cancel a write still pending
    reply(res, 200, "text/plain", "bye")
  }) |>
  pr_run(host = "127.0.0.1", port = port, docs = FALSE, quiet = TRUE)
quit(save = "no", status = 0)
