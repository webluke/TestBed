;;;; env.lisp - loads the project-local Quicklisp (build/quicklisp, dist pinned to 2026-11-29)
;;;; for the third-party variants, and keeps ASDF's compiled files under build/quicklisp/cache/
;;;; instead of the user's home. Loaded only by the third-party variants' build lines.
(defpackage :bench-ql-env (:use :cl))
(in-package :bench-ql-env)

(defparameter *root*
  (truename (merge-pathnames "../../../" (make-pathname :name nil :type nil :version nil
                                                         :defaults *load-truename*))))

;; Hunchentoot without cl+ssl/OpenSSL (the spec's install note); harmless for the other systems.
(pushnew :hunchentoot-no-ssl *features*)

(require :asdf)
(asdf:initialize-output-translations
 `(:output-translations
   (t (,(merge-pathnames "build/quicklisp/cache/" *root*) :implementation :**/ :*.*.*))
   :ignore-inherited-configuration))
(load (merge-pathnames "build/quicklisp/setup.lisp" *root*))
