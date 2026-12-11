;;;; Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
;;;; maths, crop, show the result in a window, read the centre pixel back from the image object the
;;;; window shows, save the crop as a PPM and print its per-channel sums.
;;;;
;;;; Pixel maths: the RGB bytes stay in one (UNSIGNED-BYTE 8) vector. Brightness and contrast are
;;;; folded into one 256-entry table (the same steps, applied per value); the blur is separable
;;;; with exact sums: a horizontal [1 4 6 4 1] pass into an (UNSIGNED-BYTE 16) vector (sums up to
;;;; 4080), then the vertical pass with the +128 and the floor division by 256 at the end. Edges
;;;; are clamped. Every step runs over the whole image, then the crop is copied out.
;;;;
;;;; GUI (tier 3, the raw OS API through SBCL's built-in FFI, SB-ALIEN, as in ui-window.lisp):
;;;;   * Windows: a 32-bit top-down DIB section (gdi32 CreateDIBSection) holds the crop; a STATIC
;;;;     control with SS_BITMAP shows it (STM_SETIMAGE), in a window whose procedure is
;;;;     DefWindowProcW itself. The centre pixel is read from the DIB section's bits.
;;;;   * Linux: Xlib. The crop is an XImage (XCreateImage, pixels set with XPutPixel through the
;;;;     visual's masks) drawn with XPutImage on Expose; the centre pixel is read with XGetPixel.
;;;;   * macOS: AppKit through the Objective-C runtime: an NSBitmapImageRep (24-bit RGB) inside an
;;;;     NSImage in an NSImageView; the centre pixel is read with -getPixel:atX:y:.
;;;; Float traps are masked around the GUI calls. With BENCH_HOLD_MS set (for screenshots only)
;;;; the window stays up after the output with the event loop running. See hello.lisp for the
;;;; script/image dual use of this file.

(defpackage :bench-photo (:use :cl :sb-alien :sb-sys))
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

(defmacro with-c-string ((sap string external-format) &body body)
  "Bind SAP to a pinned, zero-terminated encoding of STRING for the dynamic extent of BODY."
  (let ((octets (gensym)))
    `(let ((,octets (sb-ext:string-to-octets (concatenate 'string ,string (string (code-char 0)))
                                             :external-format ,external-format)))
       (with-pinned-objects (,octets)
         (let ((,sap (vector-sap ,octets)))
           ,@body)))))

(defun null-sap () (int-sap 0))

;;; ---- Windows ----
#+win32
(progn
  (load-shared-object "user32.dll")
  (load-shared-object "gdi32.dll")

  (define-alien-routine ("GetModuleHandleW" get-module-handle) system-area-pointer (name system-area-pointer))
  (define-alien-routine ("LoadCursorW" load-cursor) system-area-pointer (inst system-area-pointer) (id unsigned-long-long))
  (define-alien-routine ("RegisterClassExW" register-class-ex) unsigned-short (wc system-area-pointer))
  (define-alien-routine ("AdjustWindowRectEx" adjust-window-rect-ex) int
    (rect system-area-pointer) (style unsigned-int) (menu int) (ex-style unsigned-int))
  (define-alien-routine ("CreateWindowExW" create-window-ex) system-area-pointer
    (ex-style unsigned-int) (class system-area-pointer) (title system-area-pointer) (style unsigned-int)
    (x int) (y int) (w int) (h int)
    (parent system-area-pointer) (menu system-area-pointer) (inst system-area-pointer) (param system-area-pointer))
  (define-alien-routine ("ShowWindow" show-window) int (hwnd system-area-pointer) (cmd int))
  (define-alien-routine ("UpdateWindow" update-window) int (hwnd system-area-pointer))
  (define-alien-routine ("DestroyWindow" destroy-window) int (hwnd system-area-pointer))
  (define-alien-routine ("SendMessageW" send-message) long-long
    (hwnd system-area-pointer) (msg unsigned-int) (wparam unsigned-long-long) (lparam long-long))
  (define-alien-routine ("PeekMessageW" peek-message) int
    (msg system-area-pointer) (hwnd system-area-pointer) (min unsigned-int) (max unsigned-int) (remove unsigned-int))
  (define-alien-routine ("GetMessageW" get-message) int
    (msg system-area-pointer) (hwnd system-area-pointer) (min unsigned-int) (max unsigned-int))
  (define-alien-routine ("TranslateMessage" translate-message) int (msg system-area-pointer))
  (define-alien-routine ("DispatchMessageW" dispatch-message) long-long (msg system-area-pointer))
  (define-alien-routine ("SetTimer" set-timer) unsigned-long-long
    (hwnd system-area-pointer) (id unsigned-long-long) (ms unsigned-int) (proc system-area-pointer))
  (define-alien-routine ("KillTimer" kill-timer) int (hwnd system-area-pointer) (id unsigned-long-long))
  (define-alien-routine ("GetWindowTextLengthW" get-window-text-length) int (hwnd system-area-pointer))
  (define-alien-routine ("GetWindowTextW" get-window-text) int (hwnd system-area-pointer) (buf system-area-pointer) (max int))
  (define-alien-routine ("CreateDIBSection" create-dib-section) system-area-pointer
    (hdc system-area-pointer) (bmi system-area-pointer) (usage unsigned-int) (bits system-area-pointer)
    (section system-area-pointer) (offset unsigned-int))
  (define-alien-routine ("DeleteObject" delete-object) int (object system-area-pointer))

  (defconstant +ws-overlappedwindow+ #x00CF0000)
  (defconstant +ws-child+ #x40000000)
  (defconstant +ws-visible+ #x10000000)
  (defconstant +ss-bitmap+ #x000E)
  (defconstant +stm-setimage+ #x0172)
  (defconstant +wm-timer+ #x0113)

  (defun pump-messages ()
    (let ((msg (make-array 48 :element-type '(unsigned-byte 8))))
      (with-pinned-objects (msg)
        (loop until (zerop (peek-message (vector-sap msg) (null-sap) 0 0 1)) ; PM_REMOVE
              do (translate-message (vector-sap msg))
                 (dispatch-message (vector-sap msg))))))

  (defun window-text (hwnd)
    (let* ((n (get-window-text-length hwnd))
           (buf (make-array (* 2 (1+ n)) :element-type '(unsigned-byte 8))))
      (with-pinned-objects (buf)
        (let ((got (get-window-text hwnd (vector-sap buf) (1+ n))))
          (sb-ext:octets-to-string buf :external-format :utf-16le :end (* 2 got))))))

  (defun make-dib (img w h)
    "A 32-bit top-down DIB section holding IMG. Returns (values hbitmap bits-sap)."
    (declare (optimize speed) (type octets img) (type (integer 1 65535) w h))
    (let ((bmi (make-array 44 :element-type '(unsigned-byte 8) :initial-element 0))
          (cell (make-array 8 :element-type '(unsigned-byte 8) :initial-element 0)))
      (with-pinned-objects (bmi cell)
        (let ((p (vector-sap bmi)))
          (setf (sap-ref-32 p 0) 40                                  ; BITMAPINFOHEADER.biSize
                (signed-sap-ref-32 p 4) w
                (signed-sap-ref-32 p 8) (- h)                        ; negative: top-down rows
                (sap-ref-16 p 12) 1                                  ; biPlanes
                (sap-ref-16 p 14) 32))                               ; biBitCount; biCompression = BI_RGB
        (let ((hbm (create-dib-section (null-sap) (vector-sap bmi) 0 (vector-sap cell) (null-sap) 0))
              (bits (sap-ref-sap (vector-sap cell) 0)))
          (when (zerop (sap-int hbm)) (error "CreateDIBSection failed"))
          (dotimes (i (* w h))
            (setf (sap-ref-32 bits (* 4 i))                          ; BGRX in memory
                  (logior (ash (aref img (* 3 i)) 16) (ash (aref img (+ 1 (* 3 i))) 8) (aref img (+ 2 (* 3 i))))))
          (values hbm bits)))))

  (defun hold-window (hwnd ms)
    "Screenshots only: keep the window up for MS milliseconds with the message loop running."
    (set-timer hwnd #xB0D ms (null-sap))
    (let ((msg (make-array 48 :element-type '(unsigned-byte 8))))
      (with-pinned-objects (msg)
        (loop while (plusp (get-message (vector-sap msg) (null-sap) 0 0))
              until (and (= (sap-ref-32 (vector-sap msg) 8) +wm-timer+)   ; MSG.message
                         (sap= (sap-ref-sap (vector-sap msg) 0) hwnd)     ; MSG.hwnd
                         (= (sap-ref-64 (vector-sap msg) 16) #xB0D))      ; MSG.wParam: our timer
              do (translate-message (vector-sap msg))
                 (dispatch-message (vector-sap msg)))))
    (kill-timer hwnd #xB0D))

  (defun show (img w h report)
    "Show IMG (W x H) in a window, call REPORT with the title and the centre pixel (r g b)."
    (let ((hinst (get-module-handle (null-sap)))
          (wc (make-array 80 :element-type '(unsigned-byte 8) :initial-element 0))
          (rect (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0)))
      (with-c-string (cls "BenchPhoto" :utf-16le)
        (with-pinned-objects (wc)                                        ; WNDCLASSEXW
          (let ((p (vector-sap wc)))
            (setf (sap-ref-32 p 0) 80
                  (sap-ref-sap p 8) (alien-sap (extern-alien "DefWindowProcW" (function long-long)))
                  (sap-ref-sap p 24) hinst
                  (sap-ref-sap p 40) (load-cursor (null-sap) 32512)
                  (sap-ref-sap p 48) (int-sap 6)
                  (sap-ref-sap p 64) cls)
            (when (zerop (register-class-ex p)) (error "RegisterClassExW failed"))))
        (with-pinned-objects (rect)                                      ; client area w x h
          (let ((p (vector-sap rect)))
            (setf (signed-sap-ref-32 p 8) w (signed-sap-ref-32 p 12) h)
            (adjust-window-rect-ex p +ws-overlappedwindow+ 0 0)))
        (flet ((r (i) (with-pinned-objects (rect) (signed-sap-ref-32 (vector-sap rect) (* 4 i)))))
          (multiple-value-bind (hbm bits) (make-dib img w h)
            (let* ((hwnd (with-c-string (title "Photo" :utf-16le)
                           (create-window-ex 0 cls title +ws-overlappedwindow+ #x-80000000 #x-80000000
                                             (- (r 2) (r 0)) (- (r 3) (r 1)) (null-sap) (null-sap) hinst (null-sap))))
                   (view (with-c-string (c "STATIC" :utf-16le)
                           (with-c-string (s "" :utf-16le)
                             (create-window-ex 0 c s (logior +ws-child+ +ws-visible+ +ss-bitmap+) 0 0 w h
                                               hwnd (null-sap) hinst (null-sap))))))
              (when (or (zerop (sap-int hwnd)) (zerop (sap-int view))) (error "CreateWindowExW failed"))
              (send-message view +stm-setimage+ 0                          ; IMAGE_BITMAP; handles are
                            (let ((v (sap-int hbm))) (if (logbitp 63 v) (- v (ash 1 64)) v))) ; sign-extended
              (show-window hwnd 1)
              (update-window hwnd)                                       ; returns after WM_PAINT
              (pump-messages)                                            ; the image control paints too
              (let ((px (sap-ref-32 bits (* 4 (+ (* (floor h 2) w) (floor w 2))))))
                (funcall report (window-text hwnd) (ldb (byte 8 16) px) (ldb (byte 8 8) px) (ldb (byte 8 0) px)))
              ;; Screenshots only (bench shots): keep the window up with the message loop running.
              (let ((ms (hold-ms)))
                (when ms (hold-window hwnd ms)))
              (destroy-window hwnd)
              (pump-messages)
              (delete-object hbm))))))))

;;; ---- Linux ----
#+linux
(progn
  (load-shared-object "libX11.so.6")

  (define-alien-routine ("XOpenDisplay" x-open-display) system-area-pointer (name system-area-pointer))
  (define-alien-routine ("XDefaultScreen" x-default-screen) int (dpy system-area-pointer))
  (define-alien-routine ("XRootWindow" x-root-window) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XBlackPixel" x-black-pixel) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XWhitePixel" x-white-pixel) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XDefaultGC" x-default-gc) system-area-pointer (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XDefaultVisual" x-default-visual) system-area-pointer (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XDefaultDepth" x-default-depth) int (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XConnectionNumber" x-connection-number) int (dpy system-area-pointer))
  (define-alien-routine ("XCreateSimpleWindow" x-create-simple-window) unsigned-long
    (dpy system-area-pointer) (parent unsigned-long) (x int) (y int) (w unsigned-int) (h unsigned-int)
    (border-width unsigned-int) (border unsigned-long) (background unsigned-long))
  (define-alien-routine ("XCreateImage" x-create-image) system-area-pointer
    (dpy system-area-pointer) (visual system-area-pointer) (depth unsigned-int) (format int) (offset int)
    (data system-area-pointer) (w unsigned-int) (h unsigned-int) (pad int) (bytes-per-line int))
  (define-alien-routine ("XPutPixel" x-put-pixel) int (image system-area-pointer) (x int) (y int) (pixel unsigned-long))
  (define-alien-routine ("XGetPixel" x-get-pixel) unsigned-long (image system-area-pointer) (x int) (y int))
  (define-alien-routine ("XPutImage" x-put-image) int
    (dpy system-area-pointer) (d unsigned-long) (gc system-area-pointer) (image system-area-pointer)
    (sx int) (sy int) (dx int) (dy int) (w unsigned-int) (h unsigned-int))
  (define-alien-routine ("XDestroyImage" x-destroy-image) int (image system-area-pointer))
  (define-alien-routine ("XStoreName" x-store-name) int (dpy system-area-pointer) (w unsigned-long) (name system-area-pointer))
  (define-alien-routine ("XFetchName" x-fetch-name) int (dpy system-area-pointer) (w unsigned-long) (name system-area-pointer))
  (define-alien-routine ("XFree" x-free) int (data system-area-pointer))
  (define-alien-routine ("XSelectInput" x-select-input) int (dpy system-area-pointer) (w unsigned-long) (mask long))
  (define-alien-routine ("XMapWindow" x-map-window) int (dpy system-area-pointer) (w unsigned-long))
  (define-alien-routine ("XNextEvent" x-next-event) int (dpy system-area-pointer) (event system-area-pointer))
  (define-alien-routine ("XPending" x-pending) int (dpy system-area-pointer))
  (define-alien-routine ("XFlush" x-flush) int (dpy system-area-pointer))
  (define-alien-routine ("XSync" x-sync) int (dpy system-area-pointer) (discard int))
  (define-alien-routine ("XDestroyWindow" x-destroy-window) int (dpy system-area-pointer) (w unsigned-long))
  (define-alien-routine ("XCloseDisplay" x-close-display) int (dpy system-area-pointer))
  (define-alien-routine ("malloc" malloc) system-area-pointer (size unsigned-long))

  (defconstant +exposure-mask+ (ash 1 15))
  (defconstant +expose+ 12)

  (defun fetch-name (dpy w)
    (let ((cell (make-array 8 :element-type '(unsigned-byte 8) :initial-element 0)))
      (with-pinned-objects (cell)
        (x-fetch-name dpy w (vector-sap cell))
        (let ((p (sap-ref-sap (vector-sap cell) 0)))
          (prog1 (loop for i from 0
                       for b = (sap-ref-8 p i)
                       until (zerop b)
                       collect (code-char b) into chars
                       finally (return (coerce chars 'string)))
            (x-free p))))))

  (defun mask-shift (mask) (loop for s from 0 below 64 until (logbitp s mask) finally (return s)))

  (defun show (img w h report)
    (let ((dpy (x-open-display (null-sap))))
      (when (zerop (sap-int dpy)) (error "cannot open the X display"))
      (let* ((screen (x-default-screen dpy))
             (visual (x-default-visual dpy screen))
             (depth (x-default-depth dpy screen))
             (gc (x-default-gc dpy screen))
             (win (x-create-simple-window dpy (x-root-window dpy screen) 0 0 w h 0
                                          (x-black-pixel dpy screen) (x-white-pixel dpy screen)))
             ;; XImage in the visual's own pixel format; XDestroyImage frees the malloc-ed data
             (image (x-create-image dpy visual depth 2 0 (malloc (* 4 w h)) w h 32 0)) ; ZPixmap
             (red-mask (sap-ref-word visual 24)) (green-mask (sap-ref-word visual 32)) (blue-mask (sap-ref-word visual 40))
             (rs (mask-shift red-mask)) (gs (mask-shift green-mask)) (bs (mask-shift blue-mask))
             (event (make-array 192 :element-type '(unsigned-byte 8))))
        (when (zerop (sap-int image)) (error "XCreateImage failed"))
        (dotimes (y h)
          (dotimes (x w)
            (let ((i (* 3 (+ (* y w) x))))
              (x-put-pixel image x y (logior (ash (aref img i) rs) (ash (aref img (1+ i)) gs) (ash (aref img (+ 2 i)) bs))))))
        (with-c-string (s "Photo" :latin-1) (x-store-name dpy win s))
        (x-select-input dpy win +exposure-mask+)
        (x-map-window dpy win)
        (with-pinned-objects (event)
          (let ((painted nil)
                (e (vector-sap event)))
            (flet ((handle ()
                     (x-next-event dpy e)
                     (when (and (= (signed-sap-ref-32 e 0) +expose+) (= (sap-ref-word e 32) win))
                       (x-put-image dpy win gc image 0 0 0 0 w h)
                       (setf painted t))))
              (loop until painted do (handle))                         ; first Expose of the window
              (x-sync dpy 0)
              (loop while (plusp (x-pending dpy)) do (handle))
              (let ((px (x-get-pixel image (floor w 2) (floor h 2))))
                (funcall report (fetch-name dpy win)
                         (ash (logand px red-mask) (- rs)) (ash (logand px green-mask) (- gs)) (ash (logand px blue-mask) (- bs))))
              ;; Screenshots only (bench shots): keep the window up, handling events, for BENCH_HOLD_MS.
              (let ((ms (hold-ms)))
                (when ms
                  (let ((deadline (+ (get-internal-real-time) (* ms (/ internal-time-units-per-second 1000)))))
                    (loop for left = (- deadline (get-internal-real-time))
                          while (plusp left)
                          do (loop while (plusp (x-pending dpy)) do (handle))
                             (x-flush dpy)
                             (sb-sys:wait-until-fd-usable (x-connection-number dpy) :input
                                                          (/ left internal-time-units-per-second)))))))))
        (x-destroy-image image)
        (x-destroy-window dpy win)
        (x-close-display dpy)))))

;;; ---- macOS ----
#+darwin
(progn
  (load-shared-object "/usr/lib/libobjc.A.dylib")
  (load-shared-object "/System/Library/Frameworks/AppKit.framework/AppKit")

  (define-alien-routine ("objc_getClass" objc-class) system-area-pointer (name c-string))
  (define-alien-routine ("sel_registerName" selector) system-area-pointer (name c-string))

  (defmacro send (return-type object selector &rest args)
    "[OBJECT SELECTOR ...] through objc_msgSend called with the method's exact prototype; ARGS
alternate alien types and values (an NSRect/NSSize is passed as its doubles)."
    (let ((types (loop for (type) on args by #'cddr collect type))
          (values (loop for (nil value) on args by #'cddr collect value)))
      `(alien-funcall (sap-alien (foreign-symbol-sap "objc_msgSend" nil)
                                 (function ,return-type system-area-pointer system-area-pointer ,@types))
                      ,object (selector ,selector) ,@values)))

  (defun ns-string (string)
    (send system-area-pointer (objc-class "NSString") "stringWithUTF8String:" c-string string))

  (defun alloc (class) (send system-area-pointer (objc-class class) "alloc"))

  (defun show (img w h report)
    (let ((app (send system-area-pointer (objc-class "NSApplication") "sharedApplication")))
      (send boolean app "setActivationPolicy:" long 0)
      (send void app "finishLaunching")
      (let* ((wd (coerce w 'double-float)) (hd (coerce h 'double-float))
             (window (send system-area-pointer (alloc "NSWindow") "initWithContentRect:styleMask:backing:defer:"
                           double-float 0d0 double-float 0d0 double-float wd double-float hd
                           unsigned-long 15 unsigned-long 2 boolean nil))
             ;; 24-bit RGB, rows of exactly w*3 bytes; AppKit allocates the pixel memory
             (rep (send system-area-pointer (alloc "NSBitmapImageRep")
                        "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:"
                        system-area-pointer (null-sap) long w long h long 8 long 3 boolean nil boolean nil
                        system-area-pointer (ns-string "NSDeviceRGBColorSpace") long (* 3 w) long 24))
             (data (send system-area-pointer rep "bitmapData"))
             (image (send system-area-pointer (alloc "NSImage") "initWithSize:" double-float wd double-float hd)))
        (dotimes (i (* 3 w h)) (setf (sap-ref-8 data i) (aref img i)))
        (send void image "addRepresentation:" system-area-pointer rep)
        (let ((view (send system-area-pointer (objc-class "NSImageView") "imageViewWithImage:" system-area-pointer image)))
          (send void view "setFrame:" double-float 0d0 double-float 0d0 double-float wd double-float hd)
          (send void (send system-area-pointer window "contentView") "addSubview:" system-area-pointer view))
        (send void window "setTitle:" system-area-pointer (ns-string "Photo"))
        (send void window "makeKeyAndOrderFront:" system-area-pointer (null-sap))
        (send void window "display")                                     ; draws the window now
        (send void window "displayIfNeeded")
        (let ((px (make-array 24 :element-type '(unsigned-byte 8) :initial-element 0)))
          (with-pinned-objects (px)
            (send void rep "getPixel:atX:y:" system-area-pointer (vector-sap px) long (floor w 2) long (floor h 2))
            (funcall report (send c-string (send system-area-pointer window "title") "UTF8String")
                     (sap-ref-word (vector-sap px) 0) (sap-ref-word (vector-sap px) 8) (sap-ref-word (vector-sap px) 16))))
        ;; Screenshots only (bench shots): run the event loop for BENCH_HOLD_MS.
        (let ((ms (hold-ms)))
          (when ms
            (let ((until (send system-area-pointer (objc-class "NSDate") "dateWithTimeIntervalSinceNow:"
                               double-float (/ ms 1000d0)))
                  (mode (ns-string "kCFRunLoopDefaultMode")))
              (loop for event = (send system-area-pointer app "nextEventMatchingMask:untilDate:inMode:dequeue:"
                                      unsigned-long-long #xFFFFFFFFFFFFFFFF system-area-pointer until
                                      system-area-pointer mode boolean t)
                    until (zerop (sap-int event))                        ; nil: the date has passed
                    do (send void app "sendEvent:" system-area-pointer event)))))
        (send void window "close")))))

;;; ------------------------------------------------------------------------------------------

(defun cl-user::main ()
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
            (sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact :underflow)
              (show cropped w h
                    (lambda (title r g b)
                      (format t "window=~A~%width=~D~%height=~D~%sum_r=~D~%sum_g=~D~%sum_b=~D~%center=~D,~D:~D,~D,~D~%"
                              title w h (first sums) (second sums) (third sums) (floor w 2) (floor h 2) r g b)
                      (finish-output))))))))))

#-bench-image (cl-user::main)
