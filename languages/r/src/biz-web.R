# Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
# urlencoded posts, 303 after a save, 422 with errors).
#
# Approach: base R has no HTTP server (httpuv/plumber/shiny are CRAN packages; the internal help
# server is undocumented), so HTTP/1.1 is written by hand on base R's TCP sockets, as in the http
# task: serverSocket() listens, socketAccept() takes one connection at a time (the driver sends
# one request per connection with "Connection: close"), so the state needs no locking. Each
# request: request line and headers with readLines(), Content-Length bytes of body with
# readBin() (both read through the connection's buffer), one response with Content-Length.
#
# JSON: base R has none (jsonlite is CRAN), so the customers file is tokenised with one PCRE
# gregexpr() call, strings unescaped in bulk, and a small recursive descent builds the lists.
# Customers are kept as parallel vectors indexed by id. Form bodies are decoded as browsers
# encode them: split on "&", then on the first "=", "+" -> space, %XX -> byte (utils::URLdecode),
# then the bytes as UTF-8; nchar(type = "chars") counts code points for the name rule. Pages are
# built with paste0() and an HTML escaper; every response body is sent as UTF-8 bytes.
#
# Notes: serverSocket() binds all interfaces (base R has no address parameter); the harness
# connects to 127.0.0.1. Rscript's default 128-connection limit is no issue: one at a time.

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

REASON <- c("200" = "OK", "303" = "See Other", "404" = "Not Found", "422" = "Unprocessable Entity")
respond <- function(con, status, type, body, location = NULL) {
  body <- charToRaw(enc2utf8(body))
  head <- paste0("HTTP/1.1 ", status, " ", REASON[[as.character(status)]], "\r\n",
                 if (!is.null(type)) paste0("Content-Type: ", type, "\r\n"),
                 if (!is.null(location)) paste0("Location: ", location, "\r\n"),
                 "Content-Length: ", length(body), "\r\nConnection: close\r\n\r\n")
  writeBin(c(charToRaw(head), body), con)
  flush(con)
}
html <- function(con, status, text) respond(con, status, "text/html; charset=utf-8", text)
not_found <- function(con) respond(con, 404, "text/plain", "Not Found")

customer_index <- function(text) {            # a decimal id in the path, if that customer exists
  if (!grepl("^[0-9]+$", text)) return(NA_integer_)
  match(as.numeric(text), ids)
}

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
  body <- if (len > 0) readBin(con, "raw", len) else raw(0)
  parts <- strsplit(request, " ", fixed = TRUE)[[1]]
  method <- parts[1]
  target <- if (length(parts) >= 2) parts[2] else ""
  q <- regexpr("?", target, fixed = TRUE)
  path <- if (q > 0) substr(target, 1, q - 1) else target
  query <- if (q > 0) substring(target, q + 1) else ""

  if (method == "GET") {
    if (path == "/") {
      page <- last_value(parse_form(query), "page", "1")
      if (grepl("^[0-9]+$", page) && as.numeric(page) >= 1 && as.numeric(page) <= pages) {
        html(con, 200, list_page(as.numeric(page)))
        return(TRUE)
      }
    } else if (grepl("^/customers/[^/]*/edit$", path)) {
      k <- customer_index(sub("^/customers/([^/]*)/edit$", "\\1", path))
      if (!is.na(k)) {
        saved <- identical(last_value(parse_form(query), "saved", ""), "1")
        html(con, 200, edit_page(ids[k], record_values(k), saved = saved))
        return(TRUE)
      }
    } else if (path == "/shutdown") {
      respond(con, 200, "text/plain", "bye")
      return(FALSE)
    }
  } else if (method == "POST" && grepl("^/customers/[^/]*$", path)) {
    k <- customer_index(sub("^/customers/", "", path))
    if (!is.na(k)) {
      form <- parse_form(rawToChar(body))
      v <- lapply(c(name = "name", email = "email", phone = "phone", credit_limit = "credit_limit",
                    notes = "notes"), function(key) last_value(form, key, ""))
      v$active <- "active" %in% names(form)
      errors <- validate(v$name, v$email, v$credit_limit)
      if (length(errors)) {
        html(con, 422, edit_page(ids[k], v, errors = errors))
        return(TRUE)
      }
      cust$name[k] <<- v$name; cust$email[k] <<- v$email; cust$phone[k] <<- v$phone
      cust$credit[k] <<- as.numeric(v$credit_limit); cust$active[k] <<- v$active; cust$notes[k] <<- v$notes
      respond(con, 303, NULL, "", location = sprintf("/customers/%d/edit?saved=1", ids[k]))
      return(TRUE)
    }
  }
  not_found(con)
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
