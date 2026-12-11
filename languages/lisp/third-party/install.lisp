;;;; install.lisp - installs Quicklisp into build/quicklisp with the dist pinned to 2026-11-29 and
;;;; downloads + compiles the systems the third-party variants load. Run from the repo root:
;;;;   curl -o build/quicklisp-install.lisp https://beta.quicklisp.org/quicklisp.lisp
;;;;   sbcl --non-interactive --no-sysinit --no-userinit --load languages/lisp/third-party/install.lisp
;;;; On Windows McCLIM is skipped (no Windows backend).
(defparameter cl-user::*dist* "http://beta.quicklisp.org/dist/quicklisp/2026-11-29/distinfo.txt")
(unless (probe-file "build/quicklisp/setup.lisp")
  (load "build/quicklisp-install.lisp")
  (funcall (read-from-string "quicklisp-quickstart:install")
           :path (merge-pathnames "build/quicklisp/" (truename "."))
           :dist-url cl-user::*dist*))
(load (merge-pathnames "env.lisp" *load-truename*))
(in-package :cl-user)
(format t "dist: ~a~%" (funcall (read-from-string "ql-dist:version") (funcall (read-from-string "ql-dist:find-dist") "quicklisp")))
(dolist (s (append '(:hunchentoot :yason :cl-csv :cl-ppcre :dexador :opticl)
                   #-win32 '(:mcclim)))
  (funcall (read-from-string "ql:quickload") s))
;; Every release the variants pull in, with its pinned dist version, for lang.json's third_party.
(let ((dist (funcall (read-from-string "ql-dist:find-dist") "quicklisp")))
  (declare (ignorable dist))
  (with-open-file (o "build/quicklisp/LOCK.txt" :direction :output :if-exists :supersede)
    (dolist (r (funcall (read-from-string "ql-dist:installed-releases") dist))
      (format o "~a ~a~%" (funcall (read-from-string "ql-dist:name") r)
              (funcall (read-from-string "ql-dist:prefix") r)))))
