# Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
#
# Approach: all formulas are tokenised together with one vectorised gregexpr() call (PCRE), the
# tokens classified by regex and converted in bulk. Each formula is then parsed by a small
# recursive-descent parser into an R list tree; node kinds are told apart by R's types: a double
# is a number literal, an integer is a reference (the cell's index, 0 for a cell not in the
# file), a list is an operator, function or range. Refs and ranges are resolved through a dense
# row x column matrix of cell indexes (a range becomes its defined cells in row-major order).
# Cells are evaluated in dependency order with Kahn's algorithm (an explicit queue, no recursion
# over cells), so the 10,000-long chain cannot reach R's expression nesting limit; formula cells
# left when the queue runs dry are on, or downstream of, a cycle and become #CYCLE.
# Values are doubles; errors are the strings "#DIV/0", "#NUM", "#CYCLE" (is.character tells them
# apart). The formula text is never handed to R's own parser or eval(). `^` is R's power function.

path <- commandArgs(trailingOnly = TRUE)[1]
DIV0 <- "#DIV/0"; NUM <- "#NUM"; CYCLE <- "#CYCLE"

lines <- readLines(path, encoding = "UTF-8", warn = FALSE)
eq <- regexpr("=", lines, fixed = TRUE)
refs <- substr(lines, 1, eq - 1)
content <- substring(lines, eq + 1)
n <- length(lines)
if (!all(grepl("^[A-Z]+[0-9]+$", refs))) stop("bad cell ref")

col_index <- function(letters) {               # "A" = 1 ... "Z" = 26, "AA" = 27, vectorised
  v <- numeric(length(letters))
  nch <- nchar(letters)
  for (k in seq_len(max(0, nch))) {
    has <- nch >= k
    v[has] <- v[has] * 26 + match(substr(letters[has], k, k), LETTERS)
  }
  v
}
col_name <- function(k) {
  s <- ""
  while (k > 0) {
    r <- (k - 1) %% 26
    s <- paste0(LETTERS[r + 1], s)
    k <- (k - 1 - r) %/% 26
  }
  s
}

col_letters <- sub("[0-9]+$", "", refs)
cols <- col_index(col_letters)
rows <- as.numeric(sub("^[A-Z]+", "", refs))
grid <- matrix(0L, max(rows), max(cols))      # grid[row, col] = cell index, 0 = not in the file
grid[cbind(rows, cols)] <- seq_len(n)
cell_at <- function(r, c) {
  if (r >= 1 && r <= nrow(grid) && c >= 1 && c <= ncol(grid)) grid[r, c] else 0L
}
range_cells <- function(c1, r1, c2, r2) {
  rr <- seq(min(r1, r2), min(max(r1, r2), nrow(grid)))
  cc <- seq(min(c1, c2), min(max(c1, c2), ncol(grid)))
  if (min(r1, r2) > nrow(grid) || min(c1, c2) > ncol(grid)) return(integer(0))
  idx <- grid[cbind(rep(rr, each = length(cc)), rep(cc, times = length(rr)))]   # row-major
  idx[idx != 0L]
}

# ---- Tokens of every formula at once.
is_formula <- startsWith(content, "=")
ftext <- substring(content[is_formula], 2)
TOKEN <- "\\s*(?:\\d+(?:\\.\\d+)?|[A-Z]+\\d+|[A-Z]+(?=\\s*\\()|<>|<=|>=|[-+*/^(),:<>=])"
m <- gregexpr(TOKEN, ftext, perl = TRUE)
covered <- vapply(m, function(x) sum(attr(x, "match.length")), numeric(1))
if (any(covered != nchar(sub("\\s+$", "", ftext)))) stop("bad formula: ", ftext[covered != nchar(ftext)][1])
tok_all <- gsub("^\\s+", "", unlist(regmatches(ftext, m)))
tok_formula <- rep(seq_along(ftext), lengths(m))
kind_all <- ifelse(grepl("^[0-9]", tok_all), 1L,
            ifelse(grepl("^[A-Z]+[0-9]+$", tok_all), 2L,
            ifelse(grepl("^[A-Z]", tok_all), 3L, 4L)))          # 1 number 2 ref 3 function 4 op
num_all <- rep(NA_real_, length(tok_all))
num_all[kind_all == 1L] <- as.numeric(tok_all[kind_all == 1L])
ref_col <- rep(NA_real_, length(tok_all)); ref_row <- ref_col
is_ref <- kind_all == 2L
ref_col[is_ref] <- col_index(sub("[0-9]+$", "", tok_all[is_ref]))
ref_row[is_ref] <- as.numeric(sub("^[A-Z]+", "", tok_all[is_ref]))
tok_split <- split(seq_along(tok_all), factor(tok_formula, levels = seq_along(ftext)))

# ---- Recursive-descent parser over the current formula's tokens (positions in the vectors above).
tk <- integer(0); p <- 1L
peek_op <- function() if (p <= length(tk) && kind_all[tk[p]] == 4L) tok_all[tk[p]] else ""
take <- function(ops) {
  op <- peek_op()
  if (op %in% ops) { p <<- p + 1L; op } else NULL
}
expect <- function(op) if (is.null(take(op))) stop("expected '", op, "'")

parse_compare <- function() {
  a <- parse_additive()
  op <- take(c("<", ">", "<=", ">=", "=", "<>"))
  if (is.null(op)) a else list(op, a, parse_additive())
}
parse_additive <- function() {
  a <- parse_term()
  while (!is.null(op <- take(c("+", "-")))) a <- list(op, a, parse_term())
  a
}
parse_term <- function() {
  a <- parse_unary()
  while (!is.null(op <- take(c("*", "/")))) a <- list(op, a, parse_unary())
  a
}
parse_unary <- function() {
  if (!is.null(take("-"))) return(list("neg", parse_unary()))
  base <- parse_primary()
  if (!is.null(take("^"))) list("^", base, parse_unary()) else base     # right-associative
}
parse_primary <- function() {
  if (p > length(tk)) stop("unexpected end of formula")
  t <- tk[p]; p <<- p + 1L
  k <- kind_all[t]
  if (k == 1L) return(num_all[t])
  if (k == 2L) return(cell_at(ref_row[t], ref_col[t]))
  if (k == 3L) {
    expect("(")
    args <- list(parse_argument())
    while (!is.null(take(","))) args[[length(args) + 1]] <- parse_argument()
    expect(")")
    return(list("fn", tok_all[t], args))
  }
  if (tok_all[t] == "(") {
    node <- parse_compare()
    expect(")")
    return(node)
  }
  stop("unexpected token ", tok_all[t])
}
parse_argument <- function() {
  if (p + 2L <= length(tk) && kind_all[tk[p]] == 2L && tok_all[tk[p + 1L]] == ":" && kind_all[tk[p + 2L]] == 2L) {
    a <- tk[p]; b <- tk[p + 2L]
    p <<- p + 3L
    return(list("range", range_cells(ref_col[a], ref_row[a], ref_col[b], ref_row[b])))
  }
  parse_compare()
}

# Defined cells a node mentions (in any IF branch).
collect <- function(node) {
  if (is.double(node)) return(integer(0))
  if (is.integer(node)) return(node[node != 0L])
  kind <- node[[1]]
  if (kind == "range") return(node[[2]])
  if (kind == "fn") return(unlist(lapply(node[[3]], collect)))
  if (kind == "neg") return(collect(node[[2]]))
  c(collect(node[[2]]), collect(node[[3]]))
}

formula_cells <- which(is_formula)
ast <- vector("list", n)
values <- vector("list", n)                   # a double or an error string per cell
values[!is_formula] <- as.list(as.numeric(content[!is_formula]))
deps <- vector("list", n)
for (f in seq_along(formula_cells)) {
  tk <- tok_split[[f]]; p <- 1L
  node <- parse_compare()
  if (p != length(tk) + 1L) stop("trailing tokens in ", refs[formula_cells[f]])
  i <- formula_cells[f]
  ast[[i]] <- node
  deps[[i]] <- unique(collect(node))
}

# ---- Evaluation.
fin <- function(r) if (is.finite(r)) r else NUM

ev <- function(node) {
  if (is.double(node)) return(node)
  if (is.integer(node)) return(if (node == 0L) 0 else values[[node]])
  kind <- node[[1]]
  if (kind == "neg") {
    x <- ev(node[[2]])
    return(if (is.character(x)) x else -x)
  }
  if (kind == "fn") return(call_fn(node[[2]], node[[3]]))
  a <- ev(node[[2]])
  if (is.character(a)) return(a)
  b <- ev(node[[3]])
  if (is.character(b)) return(b)
  switch(kind,
    "+" = fin(a + b), "-" = fin(a - b), "*" = fin(a * b),
    "/" = if (b == 0) DIV0 else fin(a / b),
    "^" = fin(a^b),
    "<" = as.numeric(a < b), ">" = as.numeric(a > b), "<=" = as.numeric(a <= b),
    ">=" = as.numeric(a >= b), "=" = as.numeric(a == b), "<>" = as.numeric(a != b))
}

# Numbers from SUM/AVG/MIN/MAX arguments, or the first error.
arg_values <- function(args) {
  out <- list()
  for (a in args) {
    v <- if (is.list(a) && a[[1]] == "range") values[a[[2]]] else list(ev(a))
    err <- which(vapply(v, is.character, logical(1)))
    if (length(err)) return(v[[err[1]]])
    out[[length(out) + 1]] <- unlist(v, use.names = FALSE)
  }
  as.numeric(unlist(out))
}

call_fn <- function(name, args) {
  if (name == "IF") {
    c <- ev(args[[1]])
    if (is.character(c)) return(c)
    return(if (c != 0) ev(args[[2]]) else ev(args[[3]]))
  }
  if (name == "ABS") {
    x <- ev(args[[1]])
    return(if (is.character(x)) x else abs(x))
  }
  if (name == "ROUND") {
    x <- ev(args[[1]])
    if (is.character(x)) return(x)
    d <- ev(args[[2]])
    if (is.character(d)) return(d)
    k <- trunc(d)
    if (abs(k) > 15) return(NUM)
    m <- 10^abs(k)                            # exact: 10^15 < 2^53
    t <- if (k >= 0) abs(x) * m + 0.5 else abs(x) / m + 0.5
    if (!is.finite(t)) return(NUM)
    r <- if (k >= 0) floor(t) / m else floor(t) * m
    return(if (x < 0) -r else r)
  }
  vs <- arg_values(args)
  if (is.character(vs)) return(vs)
  switch(name,
    SUM = { s <- 0; for (v in vs) s <- s + v; fin(s) },
    AVG = if (length(vs) == 0) DIV0 else { s <- 0; for (v in vs) s <- s + v; fin(s / length(vs)) },
    MIN = if (length(vs) == 0) 0 else min(vs),
    MAX = if (length(vs) == 0) 0 else max(vs))
}

# Kahn's algorithm over the formula cells (constants are ready from the start).
dep_from <- unlist(deps[formula_cells], use.names = FALSE)
dep_to <- rep(formula_cells, lengths(deps[formula_cells]))
keep <- is_formula[dep_from]
dep_from <- dep_from[keep]; dep_to <- dep_to[keep]
waiting <- tabulate(dep_to, n)
users <- split(dep_to, factor(dep_from, levels = seq_len(n)))
queue <- integer(length(formula_cells))
tail <- 0L
ready <- formula_cells[waiting[formula_cells] == 0L]
queue[seq_along(ready)] <- ready
tail <- length(ready)
head <- 1L
while (head <= tail) {
  i <- queue[head]; head <- head + 1L
  values[[i]] <- ev(ast[[i]])
  for (u in users[[i]]) {
    waiting[u] <- waiting[u] - 1L
    if (waiting[u] == 0L) { tail <- tail + 1L; queue[tail] <- u }
  }
}
unset <- vapply(values, is.null, logical(1))
values[unset] <- CYCLE

is_err <- vapply(values, is.character, logical(1))
num <- rep(0, n)
num[!is_err] <- unlist(values[!is_err], use.names = FALSE)

fmt <- function(v) {
  if (is.character(v)) return(v)
  if (v == 0) return("0")                    # also for -0
  sprintf("%.10g", v)
}

out <- c(sprintf("cells=%d", n), sprintf("formulas=%d", sum(is_formula)),
         sprintf("errors=%d", sum(is_err)), sprintf("cycles=%d", sum(unset)))
pick <- seq(1, n, by = 97)
out <- c(out, sprintf("cell %s %s", refs[pick], vapply(values[pick], fmt, "")))
for (c in sort(unique(cols))) {
  in_col <- which(cols == c)
  in_col <- in_col[order(rows[in_col])]
  s <- 0
  for (i in in_col[!is_err[in_col]]) s <- s + num[i]      # ascending rows, left to right
  out <- c(out, sprintf("col %s %s %d", col_name(c), fmt(s), sum(is_err[in_col])))
}
writeLines(out)
