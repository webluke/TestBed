;;;; Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
;;;; maths, crop, show the result in a window, read the centre pixel back from the image object the
;;;; window shows, save the crop as a PPM and print its per-channel sums.
;;;;
;;;; Third-party variant "gui-mcclim": McCLIM (Quicklisp 2026-11-29) with its CLX backend (see
;;;; ui-window.lisp). The pixel maths is the stdlib row's code (one byte vector, a 256-entry tone
;;;; table, a separable blur with exact sums). The crop becomes a CLIM image: a CLIME:IMAGE-PATTERN
;;;; over a (h w) array of 32-bit ARGB pixels, drawn 1:1 by DRAW-PATTERN* in the HANDLE-REPAINT
;;;; method of a small pane class whose space requirement is exactly w x h. "Painted" = that method
;;;; ran and the output was flushed to the X server; the frame's own top-level function dispatches
;;;; events until then (see ui-window.lisp). The centre pixel is read back from the image pattern's
;;;; array (PATTERN-ARRAY), the image object the window draws.
;;;;
;;;; Built into an executable image after env.lisp has loaded the project-local Quicklisp (see
;;;; ui-window.lisp).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :mcclim :silent t))

(defpackage :bench-photo (:use :clim-lisp :clim))
(in-package :bench-photo)

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

;;; ---- PPM and pixel maths ----

(defun read-ppm (path)
  "Returns (values rgb-octets width height)."
  (let* ((bytes (with-open-file (in path :element-type '(unsigned-byte 8))
                  (let ((v (make-array (file-length in) :element-type '(unsigned-byte 8))))
                    (read-sequence v in)
                    v)))
         (pos 2))
    (unless (and (> (length bytes) 2) (= (aref bytes 0) 80) (= (aref bytes 1) 54)) (error "not a P6 PPM"))
    (flet ((number ()
             (loop while (member (aref bytes pos) '(32 9 10 13 11 12)) do (incf pos))
             (let ((n 0))
               (loop while (<= 48 (aref bytes pos) 57)
                     do (setf n (+ (* n 10) (- (aref bytes pos) 48))) (incf pos))
               n)))
      (let* ((w (number)) (h (number)) (maxval (number)))
        (unless (= maxval 255) (error "maxval must be 255"))
        (incf pos)                                               ; the one whitespace byte
        (values (subseq bytes pos (+ pos (* w h 3))) w h)))))

(defun edit-image (src w h)
  "Brightness +20, contrast x1.2 around 128, 5x5 Gaussian blur; returns a new RGB vector."
  (declare (optimize speed (safety 0)) (type octets src) (type (integer 1 65535) w h))
  (let* ((n (* w h 3))
         (lut (make-array 256 :element-type '(unsigned-byte 8)))
         (tone (make-array n :element-type '(unsigned-byte 8)))
         (hsum (make-array n :element-type '(unsigned-byte 16)))
         (out (make-array n :element-type '(unsigned-byte 8)))
         (stride (* w 3)))
    (declare (type fixnum n stride))
    (dotimes (v 256)
      (let ((tt (- (* 6 (min 255 (+ v 20))) 128)))
        (setf (aref lut v) (if (<= tt 0) 0 (min 255 (floor tt 5))))))
    (dotimes (i n) (setf (aref tone i) (aref lut (aref src i))))
    ;; horizontal pass: hsum = Σ k[dx]·tone(clamp(x+dx), y)
    (dotimes (y h)
      (let ((row (* y stride)))
        (declare (type fixnum row))
        (dotimes (x w)
          (let ((a (+ row (* 3 (max 0 (- x 2)))))
                (b (+ row (* 3 (max 0 (- x 1)))))
                (c (+ row (* 3 x)))
                (d (+ row (* 3 (min (1- w) (+ x 1)))))
                (e (+ row (* 3 (min (1- w) (+ x 2))))))
            (declare (type fixnum a b c d e))
            (dotimes (k 3)
              (setf (aref hsum (+ c k))
                    (+ (aref tone (+ a k)) (* 4 (aref tone (+ b k))) (* 6 (aref tone (+ c k)))
                       (* 4 (aref tone (+ d k))) (aref tone (+ e k)))))))))
    ;; vertical pass with rounding: out = (Σ k[dy]·hsum(x, clamp(y+dy)) + 128) / 256
    (dotimes (y h)
      (let ((a (* stride (max 0 (- y 2))))
            (b (* stride (max 0 (- y 1))))
            (c (* stride y))
            (d (* stride (min (1- h) (+ y 1))))
            (e (* stride (min (1- h) (+ y 2)))))
        (declare (type fixnum a b c d e))
        (dotimes (i stride)
          (setf (aref out (+ c i))
                (ash (+ 128 (aref hsum (+ a i)) (* 4 (aref hsum (+ b i))) (* 6 (aref hsum (+ c i)))
                        (* 4 (aref hsum (+ d i))) (aref hsum (+ e i)))
                     -8)))))
    out))

(defun crop (img w cx cy cw ch)
  (let ((out (make-array (* cw ch 3) :element-type '(unsigned-byte 8))))
    (dotimes (row ch out)
      (replace out img :start1 (* row cw 3)
                       :start2 (* 3 (+ (* (+ cy row) w) cx)) :end2 (* 3 (+ (* (+ cy row) w) cx cw))))))

(defun write-ppm (path img w h)
  (with-open-file (out path :direction :output :if-exists :supersede :element-type '(unsigned-byte 8))
    (write-sequence (map '(vector (unsigned-byte 8)) #'char-code (format nil "P6~%~D ~D~%255~%" w h)) out)
    (write-sequence img out)))

(defun hold-ms ()
  "BENCH_HOLD_MS as an integer, or NIL when it is unset or empty."
  (let ((v (sb-ext:posix-getenv "BENCH_HOLD_MS")))
    (and v (plusp (length v)) (parse-integer v :junk-allowed t))))

(defvar *painted* nil)
(defvar *image* nil "The CLIME:IMAGE-PATTERN the window shows.")

(defclass image-view (basic-gadget) ()
  (:documentation "A leaf pane that draws *IMAGE* at 1:1."))

(defmethod compose-space ((pane image-view) &key width height)
  (declare (ignore width height))
  (let ((w (pattern-width *image*)) (h (pattern-height *image*)))
    (make-space-requirement :width w :min-width w :max-width w :height h :min-height h :max-height h)))

(defmethod handle-repaint ((pane image-view) region)
  (declare (ignore region))
  (draw-pattern* pane *image* 0 0)
  (medium-finish-output (sheet-medium pane))
  (setf *painted* t))

(defun make-image-pattern (img w h)
  "The RGB bytes IMG (w x h) as an opaque ARGB image pattern."
  (let ((array (make-array (list h w) :element-type '(unsigned-byte 32))))
    (dotimes (y h)
      (dotimes (x w)
        (let ((i (* 3 (+ (* y w) x))))
          (setf (aref array y x) (logior #xFF000000 (ash (aref img i) 16) (ash (aref img (+ i 1)) 8)
                                         (aref img (+ i 2)))))))
    (make-instance 'clime:image-pattern :array array)))

(defun dispatch-events (frame &key (until (constantly nil)) ms)
  "Read and handle the frame's events until UNTIL returns true or MS milliseconds have passed."
  (let ((sheet (frame-top-level-sheet frame))
        (end (and ms (+ (get-internal-real-time) (* ms (/ internal-time-units-per-second 1000))))))
    (loop until (or (funcall until) (and end (>= (get-internal-real-time) end)))
          do (let ((event (clime:event-read-with-timeout sheet :timeout 0.02)))
               (when event (handle-event (event-sheet event) event))))))

(defvar *report* nil "Called with the window title and the centre pixel's r g b.")

(defun bench-top-level (frame &key &allow-other-keys)
  (dispatch-events frame :until (lambda () *painted*))
  (let* ((array (clime:pattern-array *image*))
         (argb (aref array (floor (array-dimension array 0) 2) (floor (array-dimension array 1) 2))))
    (funcall *report* (frame-pretty-name frame)
             (ldb (byte 8 16) argb) (ldb (byte 8 8) argb) (ldb (byte 8 0) argb)))
  (let ((ms (hold-ms)))
    (when ms (dispatch-events frame :ms ms))))

(define-application-frame photo-window ()
  ()
  (:pretty-name "Photo")
  (:panes (view (make-pane 'image-view)))
  (:layouts (default view))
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
  (destructuring-bind (in-path out-path x y w h) (rest sb-ext:*posix-argv*)
    (let ((x (parse-integer x)) (y (parse-integer y)) (w (parse-integer w)) (h (parse-integer h)))
      (multiple-value-bind (src width height) (read-ppm in-path)
        (let* ((edited (edit-image src width height))
               (cropped (crop edited width x y w h)))
          (write-ppm out-path cropped w h)
          (let ((sums (list 0 0 0)))
            (dotimes (i (* w h))
              (incf (first sums) (aref cropped (* 3 i)))
              (incf (second sums) (aref cropped (+ 1 (* 3 i))))
              (incf (third sums) (aref cropped (+ 2 (* 3 i)))))
            (setf *image* (make-image-pattern cropped w h)
                  *report* (lambda (title r g b)
                             (format t "window=~A~%width=~D~%height=~D~%sum_r=~D~%sum_g=~D~%sum_b=~D~%center=~D,~D:~D,~D,~D~%"
                                     title w h (first sums) (second sums) (third sums) (floor w 2) (floor h 2) r g b)
                             (finish-output)))
            (run-frame-top-level (make-application-frame 'photo-window)))))))
  (finish-output)
  (sb-ext:exit :code 0 :abort t))

#-bench-image (cl-user::main)
