;;;; Task: ui-list - fill the platform's standard list control with every line of a file, select
;;;; and show the middle item, wait for the paint, read the control back and exit.
;;;;
;;;; Approach (tier 3, the OS GUI API through SBCL's SB-ALIEN FFI):
;;;;   * Windows: a top-level window (window procedure = DefWindowProcW, so no Lisp callback)
;;;;     containing the standard LISTBOX control. Items are added the usual Win32 bulk way:
;;;;     WM_SETREDRAW off, LB_INITSTORAGE to preallocate, LB_ADDSTRING per line, WM_SETREDRAW on.
;;;;     LB_SETCURSEL selects item N/2 and scrolls it into view. After ShowWindow + UpdateWindow
;;;;     (+ pumping the queued paint messages) the count and texts are read back from the control
;;;;     with LB_GETCOUNT / LB_GETCURSEL / LB_GETTEXT.
;;;;   * macOS: AppKit through the Objective-C runtime (see ui-window.lisp). An NSTableView in an
;;;;     NSScrollView; the rows come from Cocoa bindings (the column's value bound to an
;;;;     NSArrayController over an NSArray of NSStrings), AppKit's standard no-code data source, so
;;;;     no Objective-C class or Lisp callback is needed. selectRowIndexes: + scrollRowToVisible:,
;;;;     display, then numberOfRows, selectedRow and preparedCellAtColumn:row: read it back.
;;;;
;;;; Common Lisp notes: see ui-window.lisp (SB-ALIEN, pinned octet vectors, float traps masked).
;;;; Linux is not supported: Xlib, the tier-3 option there, has no list control at all (a list
;;;; drawn by hand would be the custom widget the task rules out), and there is no toolkit in
;;;; SBCL. With BENCH_HOLD_MS set (for screenshots only) the window stays up after the output with
;;;; the event loop running. See hello.lisp for the script/image dual use of this file.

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
  (define-alien-routine ("GetStockObject" get-stock-object) system-area-pointer (id int))
  (define-alien-routine ("GetMessageW" get-message) int
    (msg system-area-pointer) (hwnd system-area-pointer) (min unsigned-int) (max unsigned-int))
  (define-alien-routine ("SetTimer" set-timer) unsigned-long-long
    (hwnd system-area-pointer) (id unsigned-long-long) (ms unsigned-int) (proc system-area-pointer))
  (define-alien-routine ("KillTimer" kill-timer) int (hwnd system-area-pointer) (id unsigned-long-long))

  (defconstant +ws-overlappedwindow+ #x00CF0000)
  (defconstant +listbox-style+
    (logior #x40000000 #x10000000 #x00200000 #x00800000 #x0001 #x0100)) ; WS_CHILD|WS_VISIBLE|WS_VSCROLL|WS_BORDER|LBS_NOTIFY|LBS_NOINTEGRALHEIGHT
  (defconstant +wm-setredraw+ #x000B)
  (defconstant +wm-setfont+ #x0030)
  (defconstant +lb-addstring+ #x0180)
  (defconstant +lb-setcursel+ #x0186)
  (defconstant +lb-getcursel+ #x0188)
  (defconstant +lb-gettext+ #x0189)
  (defconstant +lb-gettextlen+ #x018A)
  (defconstant +lb-getcount+ #x018B)
  (defconstant +lb-initstorage+ #x01A8)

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

  (defun item-text (box i)
    (let* ((n (send-message box +lb-gettextlen+ i 0))
           (buf (make-array (* 2 (1+ n)) :element-type '(unsigned-byte 8))))
      (with-pinned-objects (buf)
        (let ((got (send-message box +lb-gettext+ i (sap-int (vector-sap buf)))))
          (sb-ext:octets-to-string buf :external-format :utf-16le :end (* 2 got))))))

  (defun run (items report)
    (let ((hinst (get-module-handle (null-sap)))
          (wc (make-array 80 :element-type '(unsigned-byte 8) :initial-element 0))
          (rect (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))
          (n (length items)))
      (with-c-string (cls "BenchList" :utf-16le)
        (with-pinned-objects (wc)                                       ; WNDCLASSEXW
          (let ((p (vector-sap wc)))
            (setf (sap-ref-32 p 0) 80
                  (sap-ref-sap p 8) (alien-sap (extern-alien "DefWindowProcW" (function long-long)))
                  (sap-ref-sap p 24) hinst
                  (sap-ref-sap p 40) (load-cursor (null-sap) 32512)
                  (sap-ref-sap p 48) (int-sap 6)
                  (sap-ref-sap p 64) cls)
            (when (zerop (register-class-ex p)) (error "RegisterClassExW failed"))))
        (with-pinned-objects (rect)                                     ; 480x640 client area
          (let ((p (vector-sap rect)))
            (setf (signed-sap-ref-32 p 8) 480 (signed-sap-ref-32 p 12) 640)
            (adjust-window-rect-ex p +ws-overlappedwindow+ 0 0)))
        (flet ((rect-ref (i) (with-pinned-objects (rect) (signed-sap-ref-32 (vector-sap rect) (* 4 i)))))
          (let* ((hwnd (with-c-string (title "Bench List" :utf-16le)
                         (create-window-ex 0 cls title +ws-overlappedwindow+ #x-80000000 #x-80000000
                                           (- (rect-ref 2) (rect-ref 0)) (- (rect-ref 3) (rect-ref 1))
                                           (null-sap) (null-sap) hinst (null-sap))))
                 (box (with-c-string (c "LISTBOX" :utf-16le)
                        (with-c-string (s "" :utf-16le)
                          (create-window-ex 0 c s +listbox-style+ 0 0 480 640 hwnd (null-sap) hinst (null-sap))))))
            (when (or (zerop (sap-int hwnd)) (zerop (sap-int box))) (error "CreateWindowExW failed"))
            (send-message box +wm-setfont+ (sap-int (get-stock-object 17)) 0) ; DEFAULT_GUI_FONT
            ;; bulk insert
            (send-message box +wm-setredraw+ 0 0)
            (send-message box +lb-initstorage+ n (loop for item in items sum (* 2 (1+ (length item)))))
            (dolist (item items)
              (with-c-string (s item :utf-16le)
                (send-message box +lb-addstring+ 0 (sap-int s))))
            (send-message box +wm-setredraw+ 1 0)
            (send-message box +lb-setcursel+ (floor n 2) 0)           ; also scrolls it into view
            (show-window hwnd 1)                                      ; SW_SHOWNORMAL
            (update-window hwnd)
            (pump-messages)
            ;; read back from the control
            (let ((count (send-message box +lb-getcount+ 0 0)))
              (funcall report count (item-text box 0) (item-text box (1- count))
                       (item-text box (send-message box +lb-getcursel+ 0 0))))
            (let ((ms (hold-ms)))                                     ; screenshots only
              (when ms (hold-window hwnd ms)))
            (destroy-window hwnd)
            (pump-messages)))))))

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
(defun run (items report)
  (let* ((n (length items))
         (window (make-app-window "Bench List" 480d0 640d0))
         (array (send system-area-pointer (objc-class "NSMutableArray") "arrayWithCapacity:" unsigned-long n))
         (table (send system-area-pointer (alloc "NSTableView") "initWithFrame:"
                      double-float 0d0 double-float 0d0 double-float 480d0 double-float 640d0))
         (column (send system-area-pointer (alloc "NSTableColumn") "initWithIdentifier:"
                       system-area-pointer (ns-string "item")))
         (scroll (send system-area-pointer (alloc "NSScrollView") "initWithFrame:"
                       double-float 0d0 double-float 0d0 double-float 480d0 double-float 640d0)))
    ;; the rows: an NSArrayController over an NSArray of NSStrings, bound to the column
    (dolist (item items)
      (send void array "addObject:" system-area-pointer (ns-string item)))
    (let ((controller (send system-area-pointer (alloc "NSArrayController") "initWithContent:"
                            system-area-pointer array)))
      (send void column "setWidth:" double-float 460d0)
      (send void table "addTableColumn:" system-area-pointer column)
      (send void column "bind:toObject:withKeyPath:options:"
            system-area-pointer (ns-string "value") system-area-pointer controller
            system-area-pointer (ns-string "arrangedObjects.self") system-area-pointer (null-sap)))
    (send void scroll "setHasVerticalScroller:" boolean t)
    (send void scroll "setDocumentView:" system-area-pointer table)
    (send void window "setContentView:" system-area-pointer scroll)
    (send void table "selectRowIndexes:byExtendingSelection:"
          system-area-pointer (send system-area-pointer (objc-class "NSIndexSet") "indexSetWithIndex:"
                                    unsigned-long (floor n 2))
          boolean nil)
    (send void table "scrollRowToVisible:" long (floor n 2))
    (send void window "makeKeyAndOrderFront:" system-area-pointer (null-sap))
    (send void window "display")
    ;; read back from the table: row count and the cell text of rows 0, n-1 and the selected row
    (flet ((row-text (row)
             (lisp-string (send system-area-pointer
                                (send system-area-pointer table "preparedCellAtColumn:row:" long 0 long row)
                                "stringValue"))))
      (let ((count (send long table "numberOfRows")))
        (funcall report count (row-text 0) (row-text (1- count)) (row-text (send long table "selectedRow")))))
    (let ((ms (hold-ms)))                                    ; screenshots only
      (when ms (hold-events ms)))
    (send void window "close")))

(defun read-lines (path)
  (with-open-file (in path :external-format :latin-1)
    (loop for line = (read-line in nil)
          while line
          collect (string-right-trim '(#\Return) line))))

(defun cl-user::main ()
  (let ((items (read-lines (second sb-ext:*posix-argv*))))
    (sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact :underflow)
      (run items (lambda (count first last selected)
                   (format t "items=~D~%first=~A~%last=~A~%selected=~A~%" count first last selected)
                   (finish-output))))))

#-bench-image (cl-user::main)
