# Task: ui-list - fill a Tk listbox with every line of a file, select and show the middle item,
# wait for the paint, read the control back and exit.
#
# Toolkit: tcltk (base R, GUI tier 1), see ui-window.R. The standard list control is the Tk
# `listbox`. All lines go in with one `insert end item1 item2 ...` call, the same bulk path as
# tkinter's insert(END, *items); do.call() spreads the character vector into arguments.
# Tk listbox indexes are 0-based, as the spec's.

library(tcltk)

items <- readLines(commandArgs(trailingOnly = TRUE)[1], encoding = "UTF-8")

main <- function() {
  root <- tktoplevel()
  tkwm.title(root, "Bench List")
  tkwm.geometry(root, "480x640")
  box <- tklistbox(root)
  tkpack(box, fill = "both", expand = TRUE)
  do.call(tkinsert, c(list(box, "end"), as.list(items)))
  mid <- length(items) %/% 2
  tkselection.set(box, mid)
  tksee(box, mid)

  painted <- FALSE
  tcl("update")
  tcl("after", "idle", function() painted <<- TRUE)
  while (!painted) tcl("update")

  n <- as.integer(tclvalue(tksize(box)))
  sel <- as.integer(tclvalue(tkcurselection(box)))
  cat(sprintf("items=%d\nfirst=%s\nlast=%s\nselected=%s\n", n,
              tclvalue(tkget(box, 0)), tclvalue(tkget(box, n - 1)), tclvalue(tkget(box, sel))))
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
