;;;; Task: hello - print one line. Measures start-up cost.
;;;;
;;;; Common Lisp (SBCL). The same file serves both variants:
;;;;  * sbcl-script: `sbcl --script hello.lisp` loads the source; SBCL compiles every top-level
;;;;    form to native code as it loads it, then the last form calls MAIN.
;;;;  * sbcl-image: the build loads this file with the :BENCH-IMAGE feature set (so MAIN is not
;;;;    called at load time) and saves an executable whose toplevel function is MAIN.

(defun main ()
  (write-line "Hello, World!")
  (finish-output))

#-bench-image (main)
