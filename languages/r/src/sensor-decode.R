# Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
#
# Approach: the spec's scan rule is sequential, but whether the candidate packet at a 0xA5 byte is
# valid depends only on the bytes from there on, so each 64 KiB chunk is decided with vector
# operations instead of a byte loop (a scalar loop over 150 MB would take many minutes in R):
#   1. which(buf == 0xA5) finds every candidate that has its 13 bytes of look-ahead (or the file
#      has ended); the rest waits in the carry-over for the next chunk.
#   2. Every candidate is classified at once: truncated, bad header, or a CRC-16/CCITT-FALSE
#      computed for all candidates of one packet type together (one table step per byte
#      position, bitwXor/bitwShiftL on integer vectors) and compared with the big-endian CRC.
#   3. The scan takes a valid candidate unless it starts inside the packet taken before it.
#      cummax() of the packet ends finds the candidates that can't overlap anything; only the
#      rare ones that might (a valid packet hidden in another's payload) go through a short loop.
#   4. A rejected candidate counts only if no accepted packet covers it (findInterval()).
# Gaps are counted at the start of each accepted packet that doesn't follow the previous one
# directly (plus one at the end if the file ends in skipped bytes); skipped bytes are the bytes
# not in accepted packets. Payload fields are decoded little-endian from the raw bytes; sums are
# integer-valued doubles (exact below 2^53) and every mean is rounded in integer arithmetic.

path <- commandArgs(trailingOnly = TRUE)[1]
CHUNK <- 65536L
LOOKAHEAD <- 12L                       # a packet is at most 13 bytes: start + 12
PLEN <- c(2L, 6L, 8L, 2L)              # payload length by type

TABLE <- vapply(0:255, function(n) {
  c <- bitwShiftL(n, 8L)
  for (i in 1:8) c <- if (bitwAnd(c, 0x8000L)) bitwXor(bitwShiftL(c, 1L), 0x1021L) else bitwShiftL(c, 1L)
  bitwAnd(c, 0xFFFFL)
}, integer(1))

# Running statistics per field: count, min, max, sum.
new_stat <- function() c(n = 0, lo = Inf, hi = -Inf, sum = 0)
add_stat <- function(s, v) {
  if (length(v) == 0) return(s)
  c(n = s[["n"]] + length(v), lo = min(s[["lo"]], v), hi = max(s[["hi"]], v), sum = s[["sum"]] + sum(v))
}
stats <- list(temp = new_stat(), ax = new_stat(), ay = new_stat(), az = new_stat(),
              lat = new_stat(), lon = new_stat(), battery = new_stat())
type_count <- numeric(4)
bad <- c(truncated = 0, header = 0, crc = 0)
total <- 0
gaps <- 0
packet_bytes <- 0
prev_end <- 0                          # absolute offset just after the last accepted packet

le16 <- function(buf, at) as.numeric(as.integer(buf[at]) + 256L * as.integer(buf[at + 1L]))
s16 <- function(buf, at) { v <- le16(buf, at); v - 65536 * (v >= 32768) }
s32 <- function(buf, at) {
  v <- le16(buf, at) + 65536 * le16(buf, at + 2L)
  v - 4294967296 * (v >= 2147483648)
}

con <- file(path, "rb")
buf <- raw(0)
base <- 0                              # absolute offset of buf[1]
lo <- 1L                               # first position in buf not decided yet
repeat {
  chunk <- readBin(con, "raw", CHUNK)
  eof <- length(chunk) == 0
  total <- total + length(chunk)
  buf <- c(buf, chunk)
  n <- length(buf)
  hi <- if (eof) n else n - LOOKAHEAD  # candidates up to here can be decided now
  if (hi >= lo) {
    s <- which(buf[lo:hi] == as.raw(0xA5)) + (lo - 1L)
    avail <- n - s + 1L
    type <- as.integer(buf[pmin(s + 1L, n)])
    plen <- as.integer(buf[pmin(s + 2L, n)])
    cls <- integer(length(s))          # 0 valid, 1 truncated, 2 bad header, 3 bad CRC
    cls[avail < 3L] <- 1L
    head_ok <- cls == 0L & type >= 1L & type <= 4L
    head_ok[head_ok] <- plen[head_ok] == PLEN[type[head_ok]]
    cls[cls == 0L & !head_ok] <- 2L
    cls[head_ok & avail < plen + 5L] <- 1L
    for (t in 1:4) {
      k <- which(cls == 0L & type == t)
      if (length(k) == 0) next
      at <- s[k]
      crc <- rep(0xFFFFL, length(k))
      for (j in seq_len(PLEN[t] + 2L)) {
        b <- as.integer(buf[at + j])
        crc <- bitwXor(bitwAnd(bitwShiftL(crc, 8L), 0xFFFFL), TABLE[bitwXor(bitwShiftR(crc, 8L), b) + 1L])
      }
      want <- 256L * as.integer(buf[at + PLEN[t] + 3L]) + as.integer(buf[at + PLEN[t] + 4L])
      cls[k[crc != want]] <- 3L
    }

    # Accept valid candidates unless they start inside the packet accepted before them.
    v <- which(cls == 0L)
    vs <- s[v]
    ve <- vs + plen[v] + 5L            # position just after the packet
    prev_max <- c(lo, cummax(ve))[seq_along(v)]
    conflict <- vs < prev_max
    accepted <- !conflict
    end <- lo
    for (i in which(conflict)) {
      if (!conflict[i - 1L]) end <- ve[i - 1L]   # i > 1: the first one never conflicts
      if (vs[i] >= end) {
        accepted[i] <- TRUE
        end <- ve[i]
      }
    }
    as_ <- vs[accepted]
    ae <- ve[accepted]
    at <- type[v][accepted]

    # Rejected candidates that the scan reaches (not inside an accepted packet).
    r <- which(cls != 0L)
    if (length(r)) {
      k <- findInterval(s[r], as_)
      covered <- k > 0L & s[r] < c(0L, ae)[k + 1L]
      bad <- bad + tabulate(cls[r][!covered], 3)
    }

    if (length(as_)) {
      abs_start <- base + as_ - 1
      gaps <- gaps + sum(abs_start > c(prev_end, base + ae[-length(ae)] - 1))
      prev_end <- base + ae[length(ae)] - 1
      packet_bytes <- packet_bytes + sum(ae - as_)
      type_count <- type_count + tabulate(at, 4)
      p <- as_ + 3L                    # payload positions
      stats$temp <- add_stat(stats$temp, s16(buf, p[at == 1L]))
      q <- p[at == 2L]
      stats$ax <- add_stat(stats$ax, s16(buf, q))
      stats$ay <- add_stat(stats$ay, s16(buf, q + 2L))
      stats$az <- add_stat(stats$az, s16(buf, q + 4L))
      q <- p[at == 3L]
      stats$lat <- add_stat(stats$lat, s32(buf, q))
      stats$lon <- add_stat(stats$lon, s32(buf, q + 4L))
      stats$battery <- add_stat(stats$battery, le16(buf, p[at == 4L]))
      lo <- max(hi + 1L, ae[length(ae)])
    } else {
      lo <- hi + 1L
    }
  }
  if (eof) break
  # Keep only the undecided tail.
  if (lo > 1L) {
    buf <- if (lo <= n) buf[lo:n] else raw(0)
    base <- base + lo - 1
    lo <- 1L
  }
}
close(con)
if (total > prev_end) gaps <- gaps + 1

mean_of <- function(s) {               # sum / count rounded half away from zero
  q <- (2 * abs(s[["sum"]]) + s[["n"]]) %/% (2 * s[["n"]])
  if (s[["sum"]] < 0 && q > 0) -q else q     # never a negative zero
}
fixed <- function(v, d) {              # integer in units of 10^-d: (-5, 2) -> "-0.05"
  scale <- 10^d
  sprintf("%s%.0f.%0*.0f", ifelse(v < 0, "-", ""), abs(v) %/% scale, d, abs(v) %% scale)
}
triple <- function(s, conv) paste(conv(s[["lo"]]), conv(s[["hi"]]), conv(mean_of(s)), sep = "/")
plain <- function(v) sprintf("%.0f", v)
deg7 <- function(v) fixed(v, 7)

out <- c(sprintf("bytes=%.0f", total), sprintf("packets=%.0f", sum(type_count)))
out <- c(out, if (type_count[1]) sprintf("temperature count=%.0f min=%s max=%s mean=%s", type_count[1],
                                         fixed(stats$temp[["lo"]], 2), fixed(stats$temp[["hi"]], 2),
                                         fixed(mean_of(stats$temp), 2)) else "temperature count=0")
out <- c(out, if (type_count[2]) sprintf("accel count=%.0f x=%s y=%s z=%s", type_count[2], triple(stats$ax, plain),
                                         triple(stats$ay, plain), triple(stats$az, plain)) else "accel count=0")
out <- c(out, if (type_count[3]) sprintf("gps count=%.0f lat=%s lon=%s", type_count[3], triple(stats$lat, deg7),
                                         triple(stats$lon, deg7)) else "gps count=0")
out <- c(out, if (type_count[4]) sprintf("battery count=%.0f min=%.0f max=%.0f mean=%.0f", type_count[4],
                                         stats$battery[["lo"]], stats$battery[["hi"]],
                                         mean_of(stats$battery)) else "battery count=0")
out <- c(out, sprintf("bad_header=%.0f", bad[["header"]]), sprintf("bad_crc=%.0f", bad[["crc"]]),
         sprintf("truncated=%.0f", bad[["truncated"]]), sprintf("gaps=%.0f", gaps),
         sprintf("skipped_bytes=%.0f", total - packet_bytes))
writeLines(out)
