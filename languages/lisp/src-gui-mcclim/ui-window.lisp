;;;; Task: ui-window - open a window with a label and a button, wait for the first paint, read the
;;;; texts back from the widgets, close.
;;;;
;;;; Third-party variant "gui-mcclim": McCLIM (Quicklisp 2026-11-29), the free implementation of
;;;; CLIM 2, with its CLX backend: it speaks the X11 protocol itself (Linux/WSLg; XQuartz on macOS;
;;;; no Windows backend). The window is an application frame (DEFINE-APPLICATION-FRAME, pretty name
;;;; "Bench") whose layout holds a LABEL-PANE and a PUSH-BUTTON gadget. The frame gets its own
;;;; top-level function instead of CLIM's command loop: it reads events from the frame's top-level
;;;; sheet (EVENT-READ-WITH-TIMEOUT) and dispatches them with HANDLE-EVENT until the label has been
;;;; repainted once ("painted" = a HANDLE-REPAINT :AFTER method on a LABEL-PANE subclass ran and
;;;; the drawing was flushed to the X server), then reads the texts back from the frame and the
;;;; gadgets, prints them and returns, which closes the frame. With BENCH_HOLD_MS set (screenshots
;;;; only) it keeps dispatching events that long first.
;;;;
;;;; Built into an executable image like the sbcl-image row: languages/lisp/third-party/env.lisp
;;;; loads the project-local Quicklisp first, so the QUICKLOAD below only loads compiled files.
;;;; The display is opened at run time (DISPLAY).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :mcclim :silent t))

(defpackage :bench-ui (:use :clim-lisp :clim))
(in-package :bench-ui)

(defvar *painted* nil)

(defclass bench-label (label-pane) ()
  (:documentation "A label that notes its first repaint."))

(defmethod handle-repaint :after ((pane bench-label) region)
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

(defun bench-top-level (frame &key &allow-other-keys)
  (dispatch-events frame :until (lambda () *painted*))
  (let ((label (find-pane-named frame 'label))
        (button (find-pane-named frame 'button)))
    (format t "window=~A~%label=~A~%button=~A~%"
            (frame-pretty-name frame) (clime:label-pane-label label) (gadget-label button))
    (finish-output))
  (let ((ms (hold-ms)))
    (when ms (dispatch-events frame :ms ms))))

(define-application-frame bench-window ()
  ()
  (:pretty-name "Bench")
  (:panes
   (label (make-pane 'bench-label :label "Hello, World!"))
   (button (make-pane 'push-button :label "Quit"
                                   :activate-callback (lambda (gadget)
                                                        (frame-exit (gadget-client gadget))))))
  (:layouts
   (default (spacing (:thickness 40)
              (vertically (:y-spacing 40) label button))))
  (:geometry :width 480 :height 320)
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
  (run-frame-top-level (make-application-frame 'bench-window))
  (finish-output)
  (sb-ext:exit :code 0 :abort t))

#-bench-image (cl-user::main)
