# Task: ui-window - open a window with a label and a button, wait for the first paint, read the
# widgets back and exit.
#
# Toolkit: tcltk, the Tk binding that is part of base R (GUI tier 1). It ships with the R
# installers for Windows and macOS (where Tk draws through XQuartz/X11) and with r-base on
# Linux; capabilities("tcltk") reports whether this build has it.
#
# Approach: as in Python's tkinter: Tcl `update` maps the window and handles every pending event,
# including the first Expose/WM_PAINT; an `after idle` callback then runs once Tk has finished
# drawing, and a second `update` dispatches it. Rscript has no Tk main loop of its own, so the
# events are pumped explicitly. Title and texts are read back from Tk (wm title, cget -text).
# The code sits in main() so that Rscript does not auto-print the Tcl results at top level.

library(tcltk)

main <- function() {
  root <- tktoplevel()
  tkwm.title(root, "Bench")
  tkwm.geometry(root, "480x320")
  label <- tklabel(root, text = "Hello, World!")
  tkpack(label, pady = 40)
  button <- tkbutton(root, text = "Quit", command = function() tkdestroy(root))
  tkpack(button)

  painted <- FALSE
  tcl("update")                                  # map the window and handle the first paint
  tcl("after", "idle", function() painted <<- TRUE)
  while (!painted) tcl("update")

  cat(sprintf("window=%s\nlabel=%s\nbutton=%s\n",
              tclvalue(tkwm.title(root)), tclvalue(tkcget(label, "-text")),
              tclvalue(tkcget(button, "-text"))))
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
