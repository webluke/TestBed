# Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
#
# Approach: one event loop over base R's socket connections. serverSocket() listens,
# socketSelect() waits until the listener or any client is readable, socketAccept() takes a new
# client as a non-blocking connection, and readBin() takes whatever bytes a readable client has
# sent. Lines are raw bytes throughout: each client has an input buffer (the bytes after its last
# "\n"), and a MSG line's text is copied into the broadcast as bytes, never decoded.
#
# Ordering: there is one thread, so the order in which lines are processed is the order of
# everything. A MSG appends "<room> <name>: <text>\n" to the output queue of every member of the
# room (sender included), and JOIN adds the member and queues its OK at the same point, so a
# member gets exactly the messages processed after its OK, each once, every sender's in order.
# After each round of reads every non-empty queue is written with one writeBin(). R writes to a
# socket until all bytes are taken (it waits for the socket to become writable), so a slow reader
# blocks the server instead of losing lines; the driver reads continuously. A write to a client
# that has gone away raises an error, which is caught and the client is dropped.
# QUIT leaves the room at once and closes the connection after its BYE is written; a client that
# disconnects (readable, but no bytes) leaves its room. SHUTDOWN writes BYE, closes every
# connection and exits with status 0.
#
# Notes: R keeps every socket in its table of connections, 128 by default (stdin, stdout and
# stderr included), which is not enough for 500 clients. The table size can only be set when R
# starts (--max-connections, R >= 4.4), and the harness's run line is the same for every R task,
# so the script first starts itself once more in a child Rscript with --max-connections=1024 and
# exits with its status; the child does the work (the harness measures both processes). R older
# than 4.4 has no such option and stays at 128. serverSocket() binds all interfaces (base R has
# no address parameter); the harness connects to 127.0.0.1.

NL <- as.raw(10L)
CR <- as.raw(13L)
MSG_PREFIX <- charToRaw("MSG ")
JOIN_RE <- "\\AJOIN [A-Za-z0-9_-]{1,32} [A-Za-z0-9_-]{1,32}\\z"
OK <- charToRaw("OK\n")
ERR <- charToRaw("ERR\n")
BYE <- charToRaw("BYE\n")
READ_SIZE <- 65536L

main <- function(port) {
  server <- serverSocket(port)
  conns <- list()                 # by client id; NULL when the slot is free
  inbuf <- list()                 # bytes received after the last "\n"
  outq <- list()                  # pending output: a list of raw vectors
  room <- character()             # NA until JOIN
  prefix <- list()                # "<room> <name>: " as bytes
  members <- new.env(hash = TRUE) # room name -> client ids, in join order
  active <- integer()             # ids of open connections

  leave <- function(id) {
    r <- room[id]
    if (!is.na(r)) {
      m <- members[[r]]
      members[[r]] <- m[m != id]
      room[id] <<- NA_character_
    }
  }

  repeat {
    ready <- socketSelect(c(list(server), conns[active]), timeout = NULL)

    if (ready[1L]) {              # a new client
      con <- socketAccept(server, blocking = FALSE, open = "r+b")
      free <- which(vapply(conns, is.null, TRUE))
      id <- if (length(free)) free[1L] else length(conns) + 1L
      conns[id] <- list(con)
      inbuf[id] <- list(raw(0))
      outq[id] <- list(list())
      room[id] <- NA_character_
      prefix[id] <- list(raw(0))
      active <- c(active, id)
    }

    closing <- integer()          # QUIT, disconnected, or a failed write
    for (id in active[ready[-1L]]) {
      chunk <- tryCatch(readBin(conns[[id]], "raw", READ_SIZE), error = function(e) raw(0))
      if (length(chunk) == 0L) {  # readable with nothing to read: the client has gone away
        leave(id)
        closing <- c(closing, id)
        next
      }
      while (length(chunk) %% READ_SIZE == 0L) {   # a full read: there may be more
        more <- tryCatch(readBin(conns[[id]], "raw", READ_SIZE), error = function(e) raw(0))
        if (length(more) == 0L) break
        chunk <- c(chunk, more)
      }
      buf <- c(inbuf[[id]], chunk)
      ends <- which(buf == NL)
      if (length(ends) == 0L) {
        inbuf[[id]] <- buf
        next
      }
      inbuf[[id]] <- buf[seq.int(ends[length(ends)] + 1L, length.out = length(buf) - ends[length(ends)])]
      starts <- c(1L, ends[-length(ends)] + 1L)

      for (k in seq_along(ends)) {
        line <- buf[seq.int(starts[k], length.out = ends[k] - starts[k])]
        n <- length(line)
        if (n > 0L && line[n] == CR) {
          line <- line[-n]
          n <- n - 1L
        }

        if (n >= 4L && !is.na(room[id]) && all(line[1:4] == MSG_PREFIX)) {
          data <- c(prefix[[id]], line[-(1:4)], NL)
          for (m in members[[room[id]]]) outq[[m]][[length(outq[[m]]) + 1L]] <- data
          next
        }
        # every other command is ASCII; a line with a NUL byte cannot be one of them
        text <- if (any(line == as.raw(0L))) "" else rawToChar(line)
        if (is.na(room[id]) && startsWith(text, "JOIN ")) {
          if (grepl(JOIN_RE, text, perl = TRUE, useBytes = TRUE)) {
            parts <- strsplit(text, " ", fixed = TRUE)[[1L]]
            room[id] <- parts[2L]
            prefix[[id]] <- charToRaw(paste0(parts[2L], " ", parts[3L], ": "))
            members[[parts[2L]]] <- c(members[[parts[2L]]], id)
            outq[[id]][[length(outq[[id]]) + 1L]] <- OK
          } else {
            outq[[id]][[length(outq[[id]]) + 1L]] <- ERR
          }
        } else if (text == "QUIT") {
          leave(id)
          outq[[id]][[length(outq[[id]]) + 1L]] <- BYE
          closing <- c(closing, id)
          break                   # anything after QUIT is not processed
        } else if (text == "SHUTDOWN") {
          tryCatch(writeBin(c(unlist(outq[[id]]), BYE), conns[[id]]), error = function(e) NULL)
          for (c2 in active) close(conns[[c2]])
          close(server)
          quit(save = "no", status = 0L)
        } else {
          outq[[id]][[length(outq[[id]]) + 1L]] <- ERR
        }
      }
    }

    for (id in active) {          # write every queue that has something in it
      if (length(outq[[id]]) == 0L) next
      ok <- tryCatch({ writeBin(unlist(outq[[id]]), conns[[id]]); TRUE }, error = function(e) FALSE)
      outq[[id]] <- list()
      if (!ok) {                  # gone away: drop it, its messages are no longer wanted
        leave(id)
        closing <- c(closing, id)
      }
    }

    for (id in unique(closing)) {
      close(conns[[id]])
      conns[id] <- list(NULL)
      inbuf[id] <- list(NULL)
      outq[id] <- list(list())
      active <- active[active != id]
    }
  }
}

args <- commandArgs(trailingOnly = TRUE)
if (getRversion() >= "4.4.0" && !nzchar(Sys.getenv("BENCH_CHAT_CHILD"))) {
  # once more with a larger connection table (see the header); stdout and stderr are shared
  script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L])
  rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  if (!file.exists(rscript)) rscript <- Sys.which("Rscript")
  Sys.setenv(BENCH_CHAT_CHILD = "1")
  status <- system2(rscript, c("--max-connections=1024", "--vanilla", shQuote(script), args[1L]))
  quit(save = "no", status = status)
}
main(as.integer(args[1L]))
