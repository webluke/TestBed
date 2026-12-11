# Task: biz-desktop - customer records desktop client: load customers from the records server,
# show them in a list and an edit form, validate and save two edits, read the widgets back.
#
# Third-party variant "net-httr2": the HTTP-client path uses httr2 1.3.0 (CRAN, on libcurl via
# the curl package) instead of base R's url(): it loads the customer list and sends customer A's
# PUT (base R's client cannot PUT at all, so the stdlib row writes that request by hand).
# req_error() turns off httr2's "4xx/5xx is an R error" rule so the status is read like any other.
# Customer B stays hand-written HTTP/1.1 over socketConnection(), as the task requires. Everything
# else (tcltk window, JSON parser, validation, output) is the stdlib row's code.
#
# GUI: tcltk (base R, GUI tier 1), see ui-window.R: a Tk listbox, entries with Tcl variables, a
# checkbutton, a text widget for the multi-line notes and a Save button. Tk keeps text as Unicode,
# so emoji, combining accents and right-to-left text come back from the widgets unchanged.
#
# HTTP: no_proxy keeps any system proxy away from the local records server (libcurl honours it).
#
# JSON: the stdlib row's hand-written parser of biz-web.R (one PCRE
# gregexpr() tokeniser plus a small recursive descent); PUT bodies are written by hand in the
# required field order with JSON escapes for '"', '\' and control characters, other text as raw
# UTF-8, and sent with a Content-Length in bytes.
# The code sits in main() so that Rscript does not auto-print the Tcl results at top level.

library(tcltk)

# ---- JSON (as in biz-web.R): numbers keep their text (attribute "text"); objects are named
#      lists, arrays unnamed lists, true/false logicals, null NULL.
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

json_string <- function(s) {                  # '"', '\' and control characters escaped
  s <- gsub("\\", "\\\\", enc2utf8(s), fixed = TRUE)
  s <- gsub('"', '\\"', s, fixed = TRUE)
  short <- c("\b" = "\\b", "\f" = "\\f", "\n" = "\\n", "\r" = "\\r", "\t" = "\\t")
  for (ch in names(short)) s <- gsub(ch, short[[ch]], s, fixed = TRUE)
  for (cp in setdiff(1:31, c(8L, 9L, 10L, 12L, 13L)))
    s <- gsub(intToUtf8(cp), sprintf("\\u%04x", cp), s, fixed = TRUE)
  paste0('"', s, '"')
}

record_json <- function(id, v) {              # the PUT body, fields in the required order
  paste0('{"id":', id, ',"name":', json_string(v$name), ',"email":', json_string(v$email),
         ',"phone":', json_string(v$phone), ',"credit_limit":', as.integer(v$credit_limit),
         ',"active":', if (v$active) "true" else "false", ',"notes":', json_string(v$notes), "}")
}

# ---- The shared rules of biz-desktop and biz-web; returns the failing fields in order.
validate <- function(v) {
  errors <- character(0)
  len <- nchar(v$name, type = "chars")        # code points
  if (len < 1 || len > 100) errors <- c(errors, "name")
  email <- v$email
  at <- regexpr("@", email, fixed = TRUE)
  domain <- substring(email, at + 1)
  if (lengths(regmatches(email, gregexpr("@", email, fixed = TRUE))) != 1 || at < 2 ||
      !grepl(".", substr(domain, 2, nchar(domain) - 1), fixed = TRUE)) errors <- c(errors, "email")
  if (!grepl("^[0-9]{1,7}$", v$credit_limit) || as.numeric(v$credit_limit) > 1000000)
    errors <- c(errors, "credit_limit")
  errors
}

# ---- HTTP.
suppressPackageStartupMessages(library(httr2))
http_get <- function(url) {                   # httr2
  resp <- request(url) |> req_perform()
  rawToChar(resp_body_raw(resp))
}
http_put <- function(url, body) {             # httr2; returns the status code
  resp <- request(url) |>
    req_method("PUT") |>
    req_body_raw(charToRaw(enc2utf8(body)), type = "application/json") |>
    req_error(is_error = function(resp) FALSE) |>
    req_perform()
  resp_status(resp)
}

raw_request <- function(port, method, path, body = NULL) {   # hand-written HTTP/1.1
  head <- paste0(method, " ", path, " HTTP/1.1\r\nHost: 127.0.0.1:", port, "\r\n")
  if (!is.null(body)) {
    body <- charToRaw(enc2utf8(body))
    head <- paste0(head, "Content-Type: application/json\r\nContent-Length: ", length(body), "\r\n")
  }
  head <- paste0(head, "Connection: close\r\n\r\n")
  con <- socketConnection("127.0.0.1", port, blocking = TRUE, open = "r+b")
  on.exit(close(con))
  writeBin(c(charToRaw(head), body), con)
  chunks <- list()
  repeat {                                    # read until the server closes the connection
    b <- readBin(con, "raw", 65536L)
    if (length(b) == 0L) break
    chunks[[length(chunks) + 1L]] <- b
  }
  resp <- unlist(chunks)
  crlf <- grepRaw("\r\n\r\n", resp, fixed = TRUE)
  lines <- strsplit(rawToChar(resp[seq_len(crlf - 1L)]), "\r\n", fixed = TRUE)[[1L]]
  status <- as.integer(strsplit(lines[1L], " ", fixed = TRUE)[[1L]][2L])
  body <- resp[-seq_len(crlf + 3L)]
  cl <- grep("^content-length:", lines, ignore.case = TRUE, value = TRUE)
  if (length(cl)) body <- body[seq_len(as.integer(sub("^[^:]*:\\s*", "", cl[1L])))]
  list(status = status, body = rawToChar(body))
}

# ---- Output escaping: \ -> \\, newline -> \n, tab -> \t.
out_esc <- function(s) {
  s <- gsub("\\", "\\\\", s, fixed = TRUE)
  s <- gsub("\n", "\\n", s, fixed = TRUE)
  gsub("\t", "\\t", s, fixed = TRUE)
}

main <- function() {
  args <- commandArgs(trailingOnly = TRUE)
  port <- as.integer(args[1L])
  edits <- json_parse(readChar(args[2L], file.size(args[2L]), useBytes = TRUE))
  Sys.setenv(no_proxy = "*")

  # 1. Load with the HTTP client.
  recs <- json_parse(http_get(sprintf("http://127.0.0.1:%d/customers", port)))$customers
  ids <- vapply(recs, function(r) as.integer(r$id), 0L)

  # 2. Window: list on the left, form on the right.
  root <- tktoplevel()
  tkwm.title(root, "Customers")
  tkwm.geometry(root, "800x600")
  left <- tkframe(root)
  form <- tkframe(root, padx = 12, pady = 12)
  tkpack(left, side = "left", fill = "both", expand = TRUE)
  tkpack(form, side = "left", fill = "both", expand = TRUE)
  scroll <- tkscrollbar(left, command = function(...) tkyview(box, ...))
  box <- tklistbox(left, exportselection = FALSE, yscrollcommand = function(...) tkset(scroll, ...))
  tkpack(scroll, side = "right", fill = "y")
  tkpack(box, side = "left", fill = "both", expand = TRUE)
  do.call(tkinsert, c(list(box, "end"), as.list(paste(ids, vapply(recs, `[[`, "", "name")))))

  vars <- list(name = tclVar(""), email = tclVar(""), phone = tclVar(""), credit_limit = tclVar(""))
  active <- tclVar("0")
  id_label <- tklabel(form, text = "")
  tkgrid(tklabel(form, text = "Id"), id_label, sticky = "w", pady = 4)
  for (f in names(vars)) {
    label <- c(name = "Name", email = "Email", phone = "Phone", credit_limit = "Credit limit")[[f]]
    tkgrid(tklabel(form, text = label), tkentry(form, textvariable = vars[[f]], width = 40),
           sticky = "w", pady = 4)
  }
  tkgrid(tklabel(form, text = "Active"), tkcheckbutton(form, variable = active), sticky = "w", pady = 4)
  notes <- tktext(form, width = 40, height = 10, wrap = "word")
  tkgrid(tklabel(form, text = "Notes"), notes, sticky = "nw", pady = 4)
  tkgrid(tklabel(form, text = ""), tkbutton(form, text = "Save"), sticky = "w", pady = 4)

  painted <- FALSE
  tcl("update")                                # map the window and handle the first paint
  tcl("after", "idle", function() painted <<- TRUE)
  while (!painted) tcl("update")

  select <- function(id) {
    tkselection.clear(box, 0, "end")
    tkselection.set(box, id - 1L)
    tksee(box, id - 1L)
  }
  set_fields <- function(v) {                  # the values a user types; active is the check box
    for (f in intersect(names(v), names(vars))) tclvalue(vars[[f]]) <- v[[f]]
    if (!is.null(v$active)) tclvalue(active) <- if (isTRUE(v$active)) "1" else "0"
    if (!is.null(v$notes)) {
      tkdelete(notes, "1.0", "end")
      tkinsert(notes, "1.0", v$notes)
    }
  }
  fill_form <- function(rec) {
    tkconfigure(id_label, text = as.integer(rec$id))
    set_fields(list(name = rec$name, email = rec$email, phone = rec$phone,
                    credit_limit = sprintf("%d", as.integer(rec$credit_limit)),
                    active = isTRUE(rec$active), notes = rec$notes))
  }
  read_form <- function() {
    v <- lapply(vars, tclvalue)
    v$active <- tclvalue(active) == "1"
    v$notes <- tclvalue(tkget(notes, "1.0", "end-1c"))
    v
  }
  set_item <- function(id, name) {             # replace one listbox row
    tkdelete(box, id - 1L)
    tkinsert(box, id - 1L, paste(id, name))
    select(id)
  }

  # 3. Customer A: invalid edit (not saved), then valid edit saved with a PUT.
  a <- as.integer(edits$a$id)
  select(a)
  fill_form(recs[[a]])
  set_fields(edits$a$invalid)
  a_errors <- validate(read_form())
  set_fields(edits$a$valid)
  v <- read_form()
  if (length(validate(v))) stop("A's valid edit failed validation")
  a_status <- http_put(sprintf("http://127.0.0.1:%d/customers/%d", port, a), record_json(a, v))
  set_item(a, v$name)

  # 4. Customer B over a raw socket: load, edit, save.
  b <- as.integer(edits$b$id)
  select(b)
  fill_form(json_parse(raw_request(port, "GET", sprintf("/customers/%d", b))$body))
  set_fields(edits$b$valid)
  v <- read_form()
  if (length(validate(v))) stop("B's valid edit failed validation")
  b_status <- raw_request(port, "PUT", sprintf("/customers/%d", b), record_json(b, v))$status
  set_item(b, v$name)

  # 5. Read everything back from the widgets.
  v <- read_form()
  out <- c(paste0("window=", tclvalue(tkwm.title(root))),
           paste0("customers=", tclvalue(tksize(box))),
           paste0("a.id=", a), paste0("a.errors=", paste(a_errors, collapse = ",")),
           paste0("a.status=", a_status), paste0("b.id=", b), paste0("b.status=", b_status),
           paste0("list.a=", out_esc(tclvalue(tkget(box, a - 1L)))),
           paste0("list.b=", out_esc(tclvalue(tkget(box, b - 1L)))),
           paste0("form.id=", tclvalue(tkcget(id_label, "-text"))),
           paste0("form.name=", out_esc(v$name)), paste0("form.email=", out_esc(v$email)),
           paste0("form.phone=", out_esc(v$phone)),
           paste0("form.credit_limit=", out_esc(v$credit_limit)),
           paste0("form.active=", if (v$active) "true" else "false"),
           paste0("form.notes=", out_esc(v$notes)))
  writeLines(enc2utf8(out), useBytes = TRUE)

  # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's event loop running.
  hold <- suppressWarnings(as.integer(Sys.getenv("BENCH_HOLD_MS")))
  if (!is.na(hold)) {
    flush(stdout())
    tcl("after", hold, "set ::bench_hold 1")
    tcl("vwait", "::bench_hold")
  }
  tkdestroy(root)
  invisible()
}

main()
