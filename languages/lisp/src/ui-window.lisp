;;;; Task: ui-window - open a window with a label and a button, wait for the first paint, read the
;;;; widgets back and exit.
;;;;
;;;; Approach (tier 3, raw OS windowing API through SBCL's built-in FFI, SB-ALIEN):
;;;;   * Windows: Win32 user32/gdi32. A window class whose window procedure is DefWindowProcW
;;;;     itself (nothing is handled, so no Lisp callback is needed), a STATIC label and a BUTTON
;;;;     child control. ShowWindow + UpdateWindow (returns after WM_PAINT has been handled), then
;;;;     the queued messages are pumped so the child controls paint too. Title and texts are read
;;;;     back with GetWindowTextW, then the window is destroyed.
;;;;   * Linux: Xlib (libX11.so.6). Xlib has no widgets, so the label and the button are child
;;;;     windows that carry their text as their WM_NAME property and draw it on Expose; the
;;;;     button has a border. The program waits for the first Expose event of the top-level
;;;;     window, then reads the three names back from the X server with XFetchName.
;;;;   * macOS: AppKit through the Objective-C runtime (libobjc + AppKit.framework): objc_getClass,
;;;;     sel_registerName and objc_msgSend called with each method's exact prototype. An NSWindow
;;;;     with an NSTextField label and an NSButton; display + displayIfNeeded draw it, then
;;;;     -title, -stringValue and -title read the texts back.
;;;;
;;;; Common Lisp notes: neither ANSI CL nor SBCL ships a GUI toolkit (CLIM/McCLIM, LTK and
;;;; cl-gtk are third-party), so the OS API is declared with DEFINE-ALIEN-ROUTINE and the
;;;; library is loaded with LOAD-SHARED-OBJECT (the image variant reopens it at start-up).
;;;; Strings are passed as pinned octet vectors (UTF-16LE for Win32, Latin-1 for Xlib) and
;;;; structs are filled with SAP-REF-* at their documented 64-bit offsets. Float traps are
;;;; masked around the GUI calls, because system GUI code may raise FP exceptions that SBCL
;;;; would otherwise turn into Lisp errors. With BENCH_HOLD_MS set (for screenshots only) the
;;;; window stays up after the output with the event loop running (a Win32 timer, a wait on the X
;;;; connection, -nextEventMatchingMask:untilDate:...). See hello.lisp for the script/image dual use.

(defpackage :bench-ui (:use :cl :sb-alien :sb-sys))
(in-package :bench-ui)

(defmacro with-c-string ((sap string external-format) &body body)
  "Bind SAP to a pinned, zero-terminated encoding of STRING for the dynamic extent of BODY."
  (let ((octets (gensym)))
    `(let ((,octets (sb-ext:string-to-octets (concatenate 'string ,string (string (code-char 0)))
                                             :external-format ,external-format)))
       (with-pinned-objects (,octets)
         (let ((,sap (vector-sap ,octets)))
           ,@body)))))

(defun null-sap () (int-sap 0))

(defun hold-ms ()
  "BENCH_HOLD_MS as an integer, or NIL when it is unset or empty (screenshots only)."
  (let ((v (sb-ext:posix-getenv "BENCH_HOLD_MS")))
    (and v (plusp (length v)) (parse-integer v :junk-allowed t))))

;;; ------------------------------------------------------------------------------------------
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
  (define-alien-routine ("TranslateMessage" translate-message) int (msg system-area-pointer))
  (define-alien-routine ("DispatchMessageW" dispatch-message) long-long (msg system-area-pointer))
  (define-alien-routine ("GetWindowTextLengthW" get-window-text-length) int (hwnd system-area-pointer))
  (define-alien-routine ("GetWindowTextW" get-window-text) int (hwnd system-area-pointer) (buf system-area-pointer) (max int))
  (define-alien-routine ("GetStockObject" get-stock-object) system-area-pointer (id int))
  (define-alien-routine ("GetMessageW" get-message) int
    (msg system-area-pointer) (hwnd system-area-pointer) (min unsigned-int) (max unsigned-int))
  (define-alien-routine ("SetTimer" set-timer) unsigned-long-long
    (hwnd system-area-pointer) (id unsigned-long-long) (ms unsigned-int) (proc system-area-pointer))
  (define-alien-routine ("KillTimer" kill-timer) int (hwnd system-area-pointer) (id unsigned-long-long))

  (defconstant +ws-overlappedwindow+ #x00CF0000)
  (defconstant +ws-child+ #x40000000)
  (defconstant +ws-visible+ #x10000000)

  (defun pump-messages ()
    (let ((msg (make-array 48 :element-type '(unsigned-byte 8))))
      (with-pinned-objects (msg)
        (loop until (zerop (peek-message (vector-sap msg) (null-sap) 0 0 1)) ; PM_REMOVE
              do (translate-message (vector-sap msg))
                 (dispatch-message (vector-sap msg))))))

  (defun hold-window (hwnd ms)
    "Screenshots only: keep the window up for MS milliseconds with the message loop running."
    (set-timer hwnd #xB0D ms (null-sap))
    (let ((msg (make-array 48 :element-type '(unsigned-byte 8))))
      (with-pinned-objects (msg)
        (loop while (plusp (get-message (vector-sap msg) (null-sap) 0 0))
              until (and (= (sap-ref-32 (vector-sap msg) 8) #x0113)       ; MSG.message = WM_TIMER
                         (sap= (sap-ref-sap (vector-sap msg) 0) hwnd)     ; MSG.hwnd
                         (= (sap-ref-64 (vector-sap msg) 16) #xB0D))      ; MSG.wParam: our timer
              do (translate-message (vector-sap msg))
                 (dispatch-message (vector-sap msg)))))
    (kill-timer hwnd #xB0D))

  (defun window-text (hwnd)
    (let* ((n (get-window-text-length hwnd))
           (buf (make-array (* 2 (1+ n)) :element-type '(unsigned-byte 8))))
      (with-pinned-objects (buf)
        (let ((got (get-window-text hwnd (vector-sap buf) (1+ n))))
          (sb-ext:octets-to-string buf :external-format :utf-16le :end (* 2 got))))))

  (defun run (report)
    (let ((hinst (get-module-handle (null-sap)))
          (wc (make-array 80 :element-type '(unsigned-byte 8) :initial-element 0))
          (rect (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0)))
      (with-c-string (cls "BenchWindow" :utf-16le)
        ;; WNDCLASSEXW
        (with-pinned-objects (wc)
          (let ((p (vector-sap wc)))
            (setf (sap-ref-32 p 0) 80                                   ; cbSize
                  (sap-ref-sap p 8) (alien-sap (extern-alien "DefWindowProcW" (function long-long))) ; lpfnWndProc
                  (sap-ref-sap p 24) hinst                              ; hInstance
                  (sap-ref-sap p 40) (load-cursor (null-sap) 32512)     ; hCursor = IDC_ARROW
                  (sap-ref-sap p 48) (int-sap 6)                        ; hbrBackground = COLOR_WINDOW+1
                  (sap-ref-sap p 64) cls)                               ; lpszClassName
            (when (zerop (register-class-ex p)) (error "RegisterClassExW failed"))))
        ;; outer size for a 480x320 client area
        (with-pinned-objects (rect)
          (let ((p (vector-sap rect)))
            (setf (signed-sap-ref-32 p 8) 480 (signed-sap-ref-32 p 12) 320)
            (adjust-window-rect-ex p +ws-overlappedwindow+ 0 0)))
        (flet ((create (class text style x y w h parent)
                 (with-c-string (c class :utf-16le)
                   (with-c-string (s text :utf-16le)
                     (create-window-ex 0 c s style x y w h parent (null-sap) hinst (null-sap)))))
               (rect-ref (i) (with-pinned-objects (rect) (signed-sap-ref-32 (vector-sap rect) (* 4 i)))))
          (let* ((hwnd (with-c-string (title "Bench" :utf-16le)
                         (create-window-ex 0 cls title +ws-overlappedwindow+ #x-80000000 #x-80000000
                                           (- (rect-ref 2) (rect-ref 0)) (- (rect-ref 3) (rect-ref 1))
                                           (null-sap) (null-sap) hinst (null-sap))))
                 (label (create "STATIC" "Hello, World!" (logior +ws-child+ +ws-visible+) 40 60 400 30 hwnd))
                 (button (create "BUTTON" "Quit" (logior +ws-child+ +ws-visible+) 190 140 100 32 hwnd))
                 (font (sap-int (get-stock-object 17))))              ; DEFAULT_GUI_FONT
            (when (zerop (sap-int hwnd)) (error "CreateWindowExW failed"))
            (send-message label #x0030 font 0)                        ; WM_SETFONT
            (send-message button #x0030 font 0)
            (show-window hwnd 1)                                      ; SW_SHOWNORMAL
            (update-window hwnd)                                      ; returns after WM_PAINT
            (pump-messages)                                           ; child controls paint too
            (funcall report (window-text hwnd) (window-text label) (window-text button))
            (let ((ms (hold-ms)))                                     ; screenshots only
              (when ms (hold-window hwnd ms)))
            (destroy-window hwnd)
            (pump-messages)))))))

;;; ------------------------------------------------------------------------------------------
#+linux
(progn
  (load-shared-object "libX11.so.6")

  (define-alien-routine ("XOpenDisplay" x-open-display) system-area-pointer (name system-area-pointer))
  (define-alien-routine ("XDefaultScreen" x-default-screen) int (dpy system-area-pointer))
  (define-alien-routine ("XRootWindow" x-root-window) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XBlackPixel" x-black-pixel) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XWhitePixel" x-white-pixel) unsigned-long (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XDefaultGC" x-default-gc) system-area-pointer (dpy system-area-pointer) (screen int))
  (define-alien-routine ("XCreateSimpleWindow" x-create-simple-window) unsigned-long
    (dpy system-area-pointer) (parent unsigned-long) (x int) (y int) (w unsigned-int) (h unsigned-int)
    (border-width unsigned-int) (border unsigned-long) (background unsigned-long))
  (define-alien-routine ("XStoreName" x-store-name) int (dpy system-area-pointer) (w unsigned-long) (name system-area-pointer))
  (define-alien-routine ("XFetchName" x-fetch-name) int (dpy system-area-pointer) (w unsigned-long) (name system-area-pointer))
  (define-alien-routine ("XFree" x-free) int (data system-area-pointer))
  (define-alien-routine ("XSelectInput" x-select-input) int (dpy system-area-pointer) (w unsigned-long) (mask long))
  (define-alien-routine ("XMapSubwindows" x-map-subwindows) int (dpy system-area-pointer) (w unsigned-long))
  (define-alien-routine ("XMapWindow" x-map-window) int (dpy system-area-pointer) (w unsigned-long))
  (define-alien-routine ("XNextEvent" x-next-event) int (dpy system-area-pointer) (event system-area-pointer))
  (define-alien-routine ("XPending" x-pending) int (dpy system-area-pointer))
  (define-alien-routine ("XSync" x-sync) int (dpy system-area-pointer) (discard int))
  (define-alien-routine ("XFlush" x-flush) int (dpy system-area-pointer))
  (define-alien-routine ("XConnectionNumber" x-connection-number) int (dpy system-area-pointer))
  (define-alien-routine ("XDrawString" x-draw-string) int
    (dpy system-area-pointer) (w unsigned-long) (gc system-area-pointer) (x int) (y int) (text system-area-pointer) (len int))
  (define-alien-routine ("XDestroyWindow" x-destroy-window) int (dpy system-area-pointer) (w unsigned-long))
  (define-alien-routine ("XCloseDisplay" x-close-display) int (dpy system-area-pointer))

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

  (defun run (report)
    (let ((dpy (x-open-display (null-sap))))
      (when (zerop (sap-int dpy)) (error "cannot open the X display"))
      (let* ((screen (x-default-screen dpy))
             (black (x-black-pixel dpy screen))
             (white (x-white-pixel dpy screen))
             (gc (x-default-gc dpy screen))
             (win (x-create-simple-window dpy (x-root-window dpy screen) 0 0 480 320 0 black white))
             (label (x-create-simple-window dpy win 40 60 400 30 0 black white))
             (button (x-create-simple-window dpy win 190 140 100 32 1 black white))
             (event (make-array 192 :element-type '(unsigned-byte 8))))
        (loop for (w text) in (list (list win "Bench") (list label "Hello, World!") (list button "Quit"))
              do (with-c-string (s text :latin-1) (x-store-name dpy w s))
                 (x-select-input dpy w +exposure-mask+))
        (x-map-subwindows dpy win)
        (x-map-window dpy win)
        (with-pinned-objects (event)
          (let ((painted nil)
                (e (vector-sap event)))
            (flet ((handle ()
                     (x-next-event dpy e)
                     (when (= (signed-sap-ref-32 e 0) +expose+)
                       (let ((w (sap-ref-word e 32)))            ; XExposeEvent.window
                         (cond ((= w win) (setf painted t))
                               ((or (= w label) (= w button))
                                ;; the "widget" draws its own name
                                (let ((text (fetch-name dpy w)))
                                  (with-c-string (s text :latin-1)
                                    (x-draw-string dpy w gc 8 20 s (length text))))))))))
              (loop until painted do (handle))                   ; first Expose of the window
              (x-sync dpy 0)
              (loop while (plusp (x-pending dpy)) do (handle))
              (funcall report (fetch-name dpy win) (fetch-name dpy label) (fetch-name dpy button))
              ;; Screenshots only: keep handling events (repaints) for BENCH_HOLD_MS.
              (let ((ms (hold-ms)))
                (when ms
                  (let ((deadline (+ (get-internal-real-time) (* ms (/ internal-time-units-per-second 1000)))))
                    (loop for left = (- deadline (get-internal-real-time))
                          while (plusp left)
                          do (loop while (plusp (x-pending dpy)) do (handle))
                             (x-flush dpy)
                             (sb-sys:wait-until-fd-usable (x-connection-number dpy) :input
                                                          (/ left internal-time-units-per-second)))))))))
        (x-destroy-window dpy win)
        (x-close-display dpy)))))

;;; ------------------------------------------------------------------------------------------
#+darwin
(progn
  (load-shared-object "/usr/lib/libobjc.A.dylib")
  (load-shared-object "/System/Library/Frameworks/AppKit.framework/AppKit")

  (define-alien-routine ("objc_getClass" objc-class) system-area-pointer (name c-string))
  (define-alien-routine ("sel_registerName" selector) system-area-pointer (name c-string))

  (defmacro send (return-type object selector &rest args)
    "[OBJECT SELECTOR ...] through objc_msgSend; ARGS alternate alien types and values. The
call uses the method's exact prototype; an NSRect argument is passed as its four doubles
(an all-double struct travels in the same registers as four double arguments)."
    (let ((types (loop for (type) on args by #'cddr collect type))
          (values (loop for (nil value) on args by #'cddr collect value)))
      `(alien-funcall (sap-alien (foreign-symbol-sap "objc_msgSend" nil)
                                 (function ,return-type system-area-pointer system-area-pointer ,@types))
                      ,object (selector ,selector) ,@values)))

  (defun ns-string (string)
    (send system-area-pointer (objc-class "NSString") "stringWithUTF8String:" c-string string))

  (defun lisp-string (ns-string)
    (send c-string ns-string "UTF8String"))

  (defun alloc (class)
    (send system-area-pointer (objc-class class) "alloc"))

  (defun make-app-window (title width height)
    "Start NSApplication and return an NSWindow (titled, closable, resizable) of the given content size."
    (let ((app (send system-area-pointer (objc-class "NSApplication") "sharedApplication")))
      (send boolean app "setActivationPolicy:" long 0)       ; NSApplicationActivationPolicyRegular
      (send void app "finishLaunching")
      (let ((window (send system-area-pointer (alloc "NSWindow") "initWithContentRect:styleMask:backing:defer:"
                          double-float 0d0 double-float 0d0 double-float width double-float height
                          unsigned-long 15 unsigned-long 2 boolean nil)))
        (send void window "setTitle:" system-area-pointer (ns-string title))
        window)))

  (defun hold-events (ms)
    "Screenshots only: run the AppKit event loop for MS milliseconds."
    (let ((app (send system-area-pointer (objc-class "NSApplication") "sharedApplication"))
          (until (send system-area-pointer (objc-class "NSDate") "dateWithTimeIntervalSinceNow:"
                       double-float (/ ms 1000d0)))
          (mode (ns-string "kCFRunLoopDefaultMode")))
      (loop for event = (send system-area-pointer app "nextEventMatchingMask:untilDate:inMode:dequeue:"
                              unsigned-long-long #xFFFFFFFFFFFFFFFF system-area-pointer until
                              system-area-pointer mode boolean t)
            until (zerop (sap-int event))                            ; nil: the date has passed
            do (send void app "sendEvent:" system-area-pointer event)))))

#+darwin
(defun run (report)
  (let* ((window (make-app-window "Bench" 480d0 320d0))
         (label (send system-area-pointer (objc-class "NSTextField") "labelWithString:"
                      system-area-pointer (ns-string "Hello, World!")))
         (button (send system-area-pointer (objc-class "NSButton") "buttonWithTitle:target:action:"
                       system-area-pointer (ns-string "Quit") system-area-pointer (null-sap) system-area-pointer (null-sap)))
         (content (send system-area-pointer window "contentView")))
    (send void label "setFrame:" double-float 40d0 double-float 230d0 double-float 400d0 double-float 30d0)
    (send void button "setFrame:" double-float 190d0 double-float 140d0 double-float 100d0 double-float 32d0)
    (send void content "addSubview:" system-area-pointer label)
    (send void content "addSubview:" system-area-pointer button)
    (send void window "makeKeyAndOrderFront:" system-area-pointer (null-sap))
    (send void window "display")                             ; draws the window and its views now
    (send void window "displayIfNeeded")
    (funcall report (lisp-string (send system-area-pointer window "title"))
             (lisp-string (send system-area-pointer label "stringValue"))
             (lisp-string (send system-area-pointer button "title")))
    (let ((ms (hold-ms)))                                    ; screenshots only
      (when ms (hold-events ms)))
    (send void window "close")))

;;; ------------------------------------------------------------------------------------------

(defun cl-user::main ()
  (sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact :underflow)
    (run (lambda (title label button)
           (format t "window=~A~%label=~A~%button=~A~%" title label button)
           (finish-output)))))

#-bench-image (cl-user::main)
