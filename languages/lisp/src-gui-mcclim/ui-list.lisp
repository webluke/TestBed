;;;; Task: ui-list - a GUI list with N items: fill, select the middle one, show, read back.
;;;;
;;;; Third-party variant "gui-mcclim": McCLIM (Quicklisp 2026-11-29) with its CLX backend (see
;;;; ui-window.lisp). The list control is CLIM's LIST-PANE gadget (McCLIM's GENERIC-LIST-PANE),
;;;; given all N lines at once as its :ITEMS sequence, in :EXCLUSIVE (single-selection) mode, inside
;;;; a SCROLLING pane. The middle item is selected by setting the gadget's value (the item string)
;;;; and scrolled into view with SCROLL-EXTENT. McCLIM's list pane draws only the visible rows, but
;;;; it measures the width of every item string once to size itself. "Painted" = a HANDLE-REPAINT
;;;; :AFTER method on a list-pane subclass ran and the output was flushed to the X server; the
;;;; frame's own top-level function dispatches events until then (see ui-window.lisp), reads the
;;;; count and the texts back from the gadget, prints them and returns, which closes the frame.
;;;;
;;;; Built into an executable image after env.lisp has loaded the project-local Quicklisp (see
;;;; ui-window.lisp).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :mcclim :silent t))

(defpackage :bench-ui-list (:use :clim-lisp :clim))
(in-package :bench-ui-list)

(defvar *painted* nil)
(defvar *lines* #())

(defclass bench-list (climi::generic-list-pane) ()
  (:documentation "McCLIM's list pane, noting its first repaint."))

(defmethod handle-repaint :after ((pane bench-list) region)
  (declare (ignore region))
  (medium-finish-output (sheet-medium pane))
  (setf *painted* t))

(defun hold-ms ()
  "BENCH_HOLD_MS as an integer, or NIL when it is unset or empty."
  (let ((v (sb-ext:posix-getenv "BENCH_HOLD_MS")))
    (and v (plusp (length v)) (parse-integer v :junk-allowed t))))

(defun dispatch-events (frame &key (until (constantly nil)) ms)
  "Read and handle the frame's events until UNTIL returns true or MS milliseconds have passed."
  (let ((sheet (frame-top-level-sheet frame))
        (end (and ms (+ (get-internal-real-time) (* ms (/ internal-time-units-per-second 1000))))))
    (loop until (or (funcall until) (and end (>= (get-internal-real-time) end)))
          do (let ((event (clime:event-read-with-timeout sheet :timeout 0.02)))
               (when event (handle-event (event-sheet event) event))))))

(defun read-lines (path)
  (with-open-file (in path :external-format :latin-1)
    (coerce (loop for line = (read-line in nil) while line collect line) 'vector)))

(defun bench-top-level (frame &key &allow-other-keys)
  (let* ((list (find-pane-named frame 'items))
         (mid (floor (length *lines*) 2)))
    (setf (gadget-value list) (aref *lines* mid))
    (scroll-extent list 0 (* mid (climi::generic-list-pane-item-height list)))
    (dispatch-events frame :until (lambda () *painted*))
    (let ((items (climi::list-pane-items list)))
      (format t "items=~D~%first=~A~%last=~A~%selected=~A~%"
              (length items) (elt items 0) (elt items (1- (length items))) (gadget-value list)))
    (finish-output))
  (let ((ms (hold-ms)))
    (when ms (dispatch-events frame :ms ms))))

(define-application-frame bench-list-window ()
  ()
  (:pretty-name "Bench List")
  (:panes
   (items (make-pane 'bench-list :items *lines* :mode :exclusive)))
  (:layouts
   (default (scrolling () items)))
  (:geometry :width 480 :height 640)
  (:top-level (bench-top-level)))

;; XQuartz (macOS) sets DISPLAY to its launchd socket, e.g.
;; "/private/tmp/com.apple.launchd.XXXX/org.xquartz:0". CLX's DISPLAY parser reads the leading "/"
;; as a "protocol/" separator and then looks the rest up as a host name, so McCLIM is given that
;; socket path as the host instead (CLX connects to "<host>:<display>" when that file exists).
;; Any other DISPLAY is left to McCLIM's usual parsing.
(defun use-launchd-display ()
  (let* ((name (sb-ext:posix-getenv "DISPLAY"))
         (colon (and name (position #\: name :from-end t))))
    (when (and colon (plusp (length name)) (char= (char name 0) #\/))
      (setf *default-server-path*
            (list :clx :host (subseq name 0 colon) :protocol :local
                       :display-id (parse-integer name :start (1+ colon) :junk-allowed t)
                       :screen-id 0)))))

(defun cl-user::main ()
  (use-launchd-display)
  (setf *lines* (read-lines (second sb-ext:*posix-argv*)))
  (run-frame-top-level (make-application-frame 'bench-list-window))
  (finish-output)
  (sb-ext:exit :code 0 :abort t))

#-bench-image (cl-user::main)
