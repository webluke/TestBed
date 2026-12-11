# Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
#
# Approach: base R has no JSON support (jsonlite is a CRAN package), so this file contains a
# complete RFC 8259 parser and a small serializer. A character-at-a-time recursive descent would
# run in R's interpreter once per character (26 MB), so the parser is vectorised instead:
#   1. Tokenise: one gregexpr() (PCRE) call splits the document into tokens (strings, numbers,
#      literals, punctuation); anything else becomes a single-character "bad" token.
#   2. Convert: strings are unescaped (all at once, with gregexpr/regmatches) and numbers
#      converted with as.numeric() over whole vectors.
#   3. Validate: nesting depth is a cumsum() over brackets; each token's enclosing container is
#      found per depth level with findInterval(); the grammar ("a key is followed by `:`",
#      "a `,` follows a value", ...) is checked as vector comparisons with the previous token.
#   4. Build the tree bottom-up, one depth level at a time: the values at level L are grouped
#      into their parent containers with a single split() per level.
# Objects become named lists, arrays unnamed lists, null becomes NULL (kept as a list element),
# true/false logicals, numbers doubles.
#
# R notes: strings are kept as UTF-8; nchar(type = "chars") counts code points, and a surrogate
# pair is combined into one code point before intToUtf8(). order(method = "radix") sorts strings
# in byte order, independent of the locale. Output goes through writeLines(useBytes = TRUE) so
# the UTF-8 bytes reach stdout unchanged on Windows too.

args <- commandArgs(trailingOnly = TRUE)

json_error <- function(...) stop("JSON error: ", ..., call. = FALSE)

# Token types
T_OBJ <- 1L; T_ENDOBJ <- 2L; T_ARR <- 3L; T_ENDARR <- 4L; T_COLON <- 5L; T_COMMA <- 6L
T_STR <- 7L; T_NUM <- 8L; T_TRUE <- 9L; T_FALSE <- 10L; T_NULL <- 11L

TOKEN_RE <- paste0(
  '"(?:[^"\\\\\\x00-\\x1f]++|\\\\.)*+"',                        # string
  '|-?(?:0|[1-9][0-9]*+)(?:\\.[0-9]++)?(?:[eE][-+]?[0-9]++)?',  # number
  '|true|false|null|[{}\\[\\]:,]',                              # literals, punctuation
  '|[^ \\t\\r\\n]')                                             # anything else: an error

UNICODE_RE <- '\\\\u[dD][89abAB][0-9a-fA-F]{2}\\\\u[dD][c-fC-F][0-9a-fA-F]{2}|\\\\u[0-9a-fA-F]{4}'
SIMPLE_ESCAPES <- c('\\"' = '"', "\\/" = "/", "\\b" = "\b", "\\f" = "\f", "\\n" = "\n",
                    "\\r" = "\r", "\\t" = "\t")

# Decodes the backslash escapes of the strings in s (which all contain at least one).
# Escapes are read left to right, so `\\` pairs are taken out first (parked as \001, a control
# character that cannot occur raw in a JSON string); every backslash left then starts a
# one-character escape or a \uXXXX escape. Fixed-string gsub() calls are much faster than a
# regmatches() replacement, which is used only for the \u escapes.
unescape <- function(s) {
  s <- gsub("\\\\", "\001", s, fixed = TRUE)
  for (e in names(SIMPLE_ESCAPES)) s <- gsub(e, SIMPLE_ESCAPES[[e]], s, fixed = TRUE)
  if (any(grepl("\\\\([^u]|$)", s, perl = TRUE))) json_error("invalid escape sequence")
  u <- grepl("\\u", s, fixed = TRUE)
  if (any(u)) {
    m <- gregexpr(UNICODE_RE, s[u], perl = TRUE)
    pieces <- regmatches(s[u], m)
    p <- unlist(pieces)
    if (sum(nchar(p)) != sum(lengths(gregexpr("\\u", s[u], fixed = TRUE))) * 6L)
      json_error("invalid \\u escape")
    cp <- strtoi(substr(p, 3L, 6L), 16L)
    pair <- nchar(p) == 12L
    cp[pair] <- 0x10000 + (cp[pair] - 0xD800) * 1024 + (strtoi(substr(p[pair], 9L, 12L), 16L) - 0xDC00)
    cp[cp >= 0xD800 & cp <= 0xDFFF] <- 0xFFFD          # lone surrogate: no UTF-8 form
    su <- s[u]
    regmatches(su, m) <- relist(intToUtf8(cp, multiple = TRUE), pieces)
    s[u] <- su
  }
  gsub("\001", "\\", s, fixed = TRUE)
}

json_parse <- function(text) {
  Encoding(text) <- "UTF-8"
  tok <- regmatches(text, gregexpr(TOKEN_RE, text, perl = TRUE, useBytes = TRUE))[[1]]
  n <- length(tok)
  if (n == 0L) json_error("empty document")
  first <- substr(tok, 1L, 1L)
  ty <- c(T_OBJ:T_STR, T_TRUE:T_NULL)[match(first, c("{", "}", "[", "]", ":", ",", '"', "t", "f", "n"))]
  ty[first %in% c("-", 0:9)] <- T_NUM
  bad <- is.na(ty) | (ty == T_STR & nchar(tok, "bytes") < 2L) |
    (ty >= T_TRUE & ty <= T_NULL & !(tok %in% c("true", "false", "null"))) |
    (ty == T_NUM & !grepl("[0-9]$", tok))
  if (any(bad)) json_error("unexpected text near token ", which(bad)[1L])

  # Scalar values, converted a whole vector at a time
  is_str <- ty == T_STR
  str <- substr(tok[is_str], 2L, nchar(tok[is_str], "bytes") - 1L)
  Encoding(str) <- "UTF-8"
  esc <- grepl("\\", str, fixed = TRUE)
  if (any(esc)) str[esc] <- unescape(str[esc])
  if (!all(validUTF8(str))) json_error("invalid UTF-8 in string")
  strv <- character(n); strv[is_str] <- str
  numv <- numeric(n); numv[ty == T_NUM] <- as.numeric(tok[ty == T_NUM])
  rm(tok, str)

  # Structure: depth, enclosing container of every token, grammar
  open <- ty == T_OBJ | ty == T_ARR
  close <- ty == T_ENDOBJ | ty == T_ENDARR
  depth <- cumsum(open) - cumsum(close)                # depth after the token
  if (any(depth < 0L) || depth[n] != 0L) json_error("unbalanced brackets")
  level <- depth - open + close                        # depth the token sits at
  parent <- integer(n)
  for (L in seq_len(max(level))) {
    opens <- which(open & depth == L)
    at <- which(level == L)
    parent[at] <- opens[findInterval(at, opens)]
  }
  ctype <- integer(n)
  ctype[level > 0L] <- ty[parent[level > 0L]]
  prev <- c(0L, ty[-n])
  key <- is_str & ctype == T_OBJ & (prev == T_OBJ | prev == T_COMMA)
  value <- (open | ty >= T_STR) & !key
  value_end <- close | (ty >= T_STR & !key)
  prev_end <- c(FALSE, value_end[-n])
  ok <- rep(TRUE, n)
  ok[value] <- ifelse(level[value] == 0L, which(value) == 1L,
               ifelse(ctype[value] == T_ARR, prev[value] == T_ARR | prev[value] == T_COMMA,
                      prev[value] == T_COLON))
  ok[ty == T_COLON] <- c(FALSE, key[-n])[ty == T_COLON]
  ok[ty == T_COMMA] <- (prev_end & level > 0L)[ty == T_COMMA]
  ok[close] <- (prev_end | c(0L, seq_len(n - 1L)) == parent)[close] & ty[close] == ty[parent[close]] + 1L
  if (!all(ok) || sum(level == 0L) != 1L) json_error("syntax error near token ", which(!ok)[1L])

  # Build the tree bottom-up. `built` holds the finished containers of the level below,
  # in the order of their opening tokens.
  scalar <- function(idx) {
    v <- vector("list", length(idx))
    t <- ty[idx]
    v[t == T_STR] <- as.list(strv[idx[t == T_STR]])
    v[t == T_NUM] <- as.list(numv[idx[t == T_NUM]])
    v[t == T_TRUE] <- list(TRUE)
    v[t == T_FALSE] <- list(FALSE)
    v                                                  # null stays NULL
  }
  built <- list(); built_at <- integer(0)
  for (L in max(level):0L) {
    idx <- which(value & level == L)
    vals <- scalar(idx)
    cont <- open[idx]
    vals[cont] <- built[match(idx[cont], built_at)]
    if (L == 0L) return(vals[[1L]])
    in_obj <- ctype[idx] == T_OBJ
    names(vals) <- ifelse(in_obj, strv[idx - 2L], "")    # key, colon, value
    owners <- which(open & level == L - 1L)
    groups <- split(vals, factor(parent[idx], levels = owners))
    names(groups) <- NULL
    arr <- ty[owners] == T_ARR
    groups[arr] <- lapply(groups[arr], unname)
    empty_obj <- !arr & lengths(groups) == 0L
    groups[empty_obj] <- list(setNames(list(), character(0)))
    built <- groups; built_at <- owners
  }
}

# Serializer for the output (named list -> object, unnamed list -> array, vectors -> scalars)
json_string <- function(s) {
  s <- gsub("\\", "\\\\", s, fixed = TRUE)
  s <- gsub('"', '\\"', s, fixed = TRUE)
  s <- gsub("\n", "\\n", s, fixed = TRUE)
  s <- gsub("\r", "\\r", s, fixed = TRUE)
  s <- gsub("\t", "\\t", s, fixed = TRUE)
  m <- gregexpr("[\001-\037]", s, perl = TRUE)
  regmatches(s, m) <- lapply(regmatches(s, m), function(c) sprintf("\\u%04x", utf8ToInt(paste(c, collapse = ""))))
  paste0('"', s, '"')
}

json_write <- function(x) {
  if (is.null(x)) return("null")
  if (is.list(x)) {
    parts <- vapply(x, json_write, "")
    if (!is.null(names(x))) {
      return(paste0("{", paste0(json_string(names(x)), ":", parts, collapse = ","), "}"))
    }
    return(paste0("[", paste(parts, collapse = ","), "]"))
  }
  if (is.character(x)) return(json_string(x))
  if (is.logical(x)) return(if (x) "true" else "false")
  as.character(x)                                      # 15 significant digits, e.g. 1e+05
}

# Main
text <- readChar(args[1], file.size(args[1]), useBytes = TRUE)
doc <- json_parse(text)
rm(text)
records <- doc$records

active <- vapply(records, function(r) isTRUE(r$active), NA)
score <- vapply(records, function(r) r$score, 0)
ids <- vapply(records, function(r) r$id, 0)
tags <- unlist(lapply(records, `[[`, "tags"))
notes <- unlist(lapply(records, `[[`, "notes"))       # unlist drops the NULLs
city <- vapply(records, function(r) r$address$city, "")

counts <- table(city)
top <- head(order(-as.vector(counts), names(counts), method = "radix"), 5)

picked <- which(active & score >= 90)
picked <- picked[order(-score[picked], ids[picked], method = "radix")]
out <- lapply(picked, function(i) {
  r <- records[[i]]
  list(id = r$id, name = r$name, city = r$address$city, score = r$score)
})
con <- file(args[2], "wb")
writeLines(json_write(out), con, sep = "", useBytes = TRUE)
close(con)

lines <- c(
  sprintf("records=%d", length(records)),
  sprintf("active=%d", sum(active)),
  sprintf("score_sum=%.2f", sum(score)),
  sprintf("unique_tags=%d", length(unique(tags))),
  sprintf("note_codepoints=%.0f", sum(nchar(notes, type = "chars"))),
  sprintf("city=%s %d", names(counts)[top], as.vector(counts)[top]))
writeLines(enc2utf8(lines), useBytes = TRUE)
