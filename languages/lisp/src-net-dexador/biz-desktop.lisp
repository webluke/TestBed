;;;; Task: biz-desktop - customer records desktop client: load customers from the records server,
;;;; show them in a list and an edit form, validate and save two edits, read the widgets back.
;;;;
;;;; GUI (tier 3, Windows and macOS) through SBCL's built-in FFI, SB-ALIEN, as in ui-window.lisp
;;;; and ui-list.lisp. The flow (RUN) is shared; each platform provides the same few widget
;;;; operations (make-ui, select-item, set-fields, read-form, relabel, ...).
;;;;   * Windows: one top-level window whose window procedure is DefWindowProcW itself (the program
;;;;     sets every widget directly, so no Lisp callback is needed) holds the standard controls: a
;;;;     LISTBOX (one "<id> <name>" item per customer), STATIC labels, single-line EDIT controls
;;;;     (ES_AUTOHSCROLL, so long names are not cut off), an auto-check-box BUTTON, a multi-line
;;;;     EDIT for the notes and a Save BUTTON. Widgets are set with SetWindowTextW / BM_SETCHECK /
;;;;     LB_SETCURSEL and read back with GetWindowTextW / BM_GETCHECK / LB_GETTEXT; a list item is
;;;;     renamed by LB_DELETESTRING + LB_INSERTSTRING at its index. The notes control uses CRLF
;;;;     internally, so "\n" is converted on the way in and out.
;;;;   * macOS: AppKit through the Objective-C runtime (objc_msgSend with each method's exact
;;;;     prototype). The list is an NSTableView whose column is bound to an NSArrayController
;;;;     over NSStrings (Cocoa bindings, as in ui-list); a row is renamed through the controller
;;;;     (removeObjectAtArrangedObjectIndex: + insertObject:atArrangedObjectIndex:) and read back
;;;;     with preparedCellAtColumn:row:. Fields are NSTextFields, the check box an NSButton
;;;;     (checkboxWithTitle:), the notes an NSTextView (setString: / string) in a scroll view.
;;;;
;;;; HTTP: third-party variant "net-dexador": the HTTP-client path uses Dexador (Quicklisp
;;;; 2026-11-29): DEX:GET loads the customer list and DEX:PUT saves customer A (on Windows Dexador
;;;; goes through WinHTTP, on macOS through usocket). Bodies are taken as octets (:FORCE-BINARY)
;;;; and decoded as UTF-8 here; a 4xx/5xx status, which Dexador signals as HTTP-REQUEST-FAILED, is
;;;; read from the condition. Customer B stays hand-written HTTP/1.1 ("Connection: close",
;;;; Content-Length bodies) on SB-BSD-SOCKETS, as the task requires. JSON is parsed and written by
;;;; the stdlib row's small hand-written routines; request bodies carry non-ASCII text as raw
;;;; UTF-8. Built into an executable image after languages/lisp/third-party/env.lisp has loaded
;;;; the project-local Quicklisp, so the QUICKLOAD below only loads compiled files.
;;;;
;;;; Not supported on Linux (Xlib, the tier-3 option there, has no list, edit or check-box
;;;; controls). Float traps are masked around the GUI calls (system
;;;; GUI code may raise FP exceptions SBCL would turn into errors). With BENCH_HOLD_MS set (for
;;;; screenshots only) the window stays up after the output with the event loop running (a Win32
;;;; timer, or nextEventMatchingMask:untilDate:...). See hello.lisp for the script/image dual use of this file.

(require :sb-bsd-sockets)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :dexador :silent t))

(defpackage :bench-biz (:use :cl :sb-alien :sb-sys))
(in-package :bench-biz)

;;; ---- JSON ----

(defun parse-json (text)
  "Objects -> (:OBJECT . alist), arrays -> lists, true/false/null -> :TRUE/:FALSE/:NULL."
  (let ((pos 0) (len (length text)))
    (labels ((fail (msg) (error "invalid JSON at ~D: ~A" pos msg))
             (peek () (if (< pos len) (char text pos) (code-char 0)))
             (skip-ws () (loop while (and (< pos len) (member (char text pos) '(#\Space #\Newline #\Return #\Tab)))
                               do (incf pos)))
             (expect (ch) (unless (char= (peek) ch) (fail (format nil "expected ~C" ch))) (incf pos))
             (value ()
               (skip-ws)
               (let ((ch (peek)))
                 (cond ((char= ch #\{) (incf pos)
                        (cons :object (members #\} (lambda ()
                                                     (skip-ws) (expect #\")
                                                     (let ((k (str))) (skip-ws) (expect #\:) (cons k (value)))))))
                       ((char= ch #\[) (incf pos) (members #\] #'value))
                       ((char= ch #\") (incf pos) (str))
                       ((char= ch #\t) (word "true" :true))
                       ((char= ch #\f) (word "false" :false))
                       ((char= ch #\n) (word "null" :null))
                       ((or (char= ch #\-) (digit-char-p ch))
                        (let ((start pos))
                          (incf pos)
                          (loop while (and (< pos len) (digit-char-p (char text pos))) do (incf pos))
                          (parse-integer text :start start :end pos)))
                       (t (fail "unexpected character")))))
             (members (close item)
               (skip-ws)
               (if (char= (peek) close)
                   (progn (incf pos) '())
                   (loop collect (funcall item)
                         do (skip-ws)
                            (cond ((char= (peek) #\,) (incf pos))
                                  ((char= (peek) close) (incf pos) (loop-finish))
                                  (t (fail "expected , or end"))))))
             (word (w result)
               (unless (and (<= (+ pos (length w)) len) (string= w text :start2 pos :end2 (+ pos (length w))))
                 (fail "bad literal"))
               (incf pos (length w))
               result)
             (hex4 () (prog1 (parse-integer text :start pos :end (+ pos 4) :radix 16) (incf pos 4)))
             (str ()
               (with-output-to-string (out)
                 (loop
                   (when (>= pos len) (fail "unterminated string"))
                   (let ((ch (char text pos)))
                     (incf pos)
                     (cond ((char= ch #\") (return))
                           ((char/= ch #\\) (write-char ch out))
                           (t (let ((esc (char text pos)))
                                (incf pos)
                                (case esc
                                  ((#\" #\\ #\/) (write-char esc out))
                                  (#\b (write-char #\Backspace out))
                                  (#\f (write-char #\Page out))
                                  (#\n (write-char #\Newline out))
                                  (#\r (write-char #\Return out))
                                  (#\t (write-char #\Tab out))
                                  (#\u (let ((code (hex4)))
                                         (when (and (<= #xD800 code #xDBFF) (< (1+ pos) len)
                                                    (char= (char text pos) #\\) (char= (char text (1+ pos)) #\u))
                                           (incf pos 2)
                                           (setf code (+ #x10000 (ash (- code #xD800) 10) (- (hex4) #xDC00))))
                                         (write-char (code-char code) out)))
                                  (t (fail "bad escape")))))))))))
      (prog1 (value)
        (skip-ws)
        (unless (= pos len) (fail "trailing data"))))))

(defun field (object key)
  "The value of KEY in a parsed object, and whether it is present."
  (let ((cell (assoc key (cdr object) :test #'string=)))
    (values (cdr cell) (and cell t))))

(defun json-string (s)
  "S as a JSON string: \" \\ and control characters escaped, everything else raw."
  (with-output-to-string (out)
    (write-char #\" out)
    (loop for ch across s
          do (case ch
               (#\" (write-string "\\\"" out))
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Return (write-string "\\r" out))
               (#\Tab (write-string "\\t" out))
               (#\Backspace (write-string "\\b" out))
               (#\Page (write-string "\\f" out))
               (t (if (< (char-code ch) 32)
                      (format out "\\u~(~4,'0X~)" (char-code ch))
                      (write-char ch out)))))
    (write-char #\" out)))

;;; ---- HTTP client (Dexador) ----

(defun client-request (method port path &optional body)
  "One request through Dexador. Returns (values status body-string)."
  (let ((url (format nil "http://127.0.0.1:~D~A" port path)))
    (multiple-value-bind (octets status)
        (handler-case
            (if (eq method :put)
                (dex:put url :content (sb-ext:string-to-octets body :external-format :utf-8)
                             :headers '(("Content-Type" . "application/json"))
                             :force-binary t :keep-alive nil)
                (dex:get url :force-binary t :keep-alive nil))
          (dex:http-request-failed (e)
            (values (dex:response-body e) (dex:response-status e))))
      (values status
              (if (stringp octets)
                  octets
                  (sb-ext:octets-to-string (coerce octets '(simple-array (unsigned-byte 8) (*)))
                                           :external-format :utf-8))))))

;;; ---- raw HTTP/1.1 over a TCP socket (customer B) ----

(defun utf8 (s) (sb-ext:string-to-octets s :external-format :utf-8))

(defun raw-request (port method path &optional body)
  "One hand-written HTTP/1.1 exchange on a new connection. Returns (values status body-string)."
  (let* ((body-octets (and body (utf8 body)))
         (crlf (coerce '(#\Return #\Newline) 'string))
         (head (with-output-to-string (h)
                 (format h "~A ~A HTTP/1.1~AHost: 127.0.0.1:~D~A" method path crlf port crlf)
                 (when body-octets
                   (format h "Content-Type: application/json~AContent-Length: ~D~A" crlf (length body-octets) crlf))
                 (format h "Connection: close~A~A" crlf crlf)))
         (socket (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp))
         (data (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (unwind-protect
         (progn
           (sb-bsd-sockets:socket-connect socket #(127 0 0 1) port)
           (let ((out (concatenate '(vector (unsigned-byte 8)) (utf8 head) (or body-octets #())))
                 (sent 0))
             (loop while (< sent (length out))
                   do (incf sent (sb-bsd-sockets:socket-send socket (subseq out sent) nil))))
           ;; read until the server closes the connection ("Connection: close")
           (let ((buf (make-array 65536 :element-type '(unsigned-byte 8))))
             (loop for n = (nth-value 1 (sb-bsd-sockets:socket-receive socket buf nil))
                   while (and n (plusp n))
                   do (loop for i below n do (vector-push-extend (aref buf i) data)))))
      (sb-bsd-sockets:socket-close socket))
    (let* ((head-end (or (search #(13 10 13 10) data) (error "no HTTP response head")))
           (head (map 'string #'code-char (subseq data 0 head-end)))
           (status (parse-integer head :start (1+ (position #\Space head)) :junk-allowed t))
           (cl (search "content-length:" (string-downcase head)))
           (length (if cl
                       (parse-integer head :start (+ cl 15) :junk-allowed t)
                       (- (length data) head-end 4))))
      (values status
              (sb-ext:octets-to-string (coerce (subseq data (+ head-end 4) (+ head-end 4 length))
                                               '(simple-array (unsigned-byte 8) (*)))
                                       :external-format :utf-8)))))

;;; ---- validation (shared with biz-web) ----

(defun validate (v)
  "V: plist :name :email :phone :credit-limit :active :notes. Returns the failing fields in order."
  (let* ((name (getf v :name)) (email (getf v :email)) (credit (getf v :credit-limit))
         (at (position #\@ email))
         (errors '()))
    (unless (<= 1 (length name) 100) (push "name" errors))   ; LENGTH counts code points
    (unless (and (= (count #\@ email) 1) (>= at 1)
                 (let ((domain (subseq email (1+ at))))
                   (and (> (length domain) 2) (find #\. domain :start 1 :end (1- (length domain))))))
      (push "email" errors))
    (unless (and (<= 1 (length credit) 7) (every (lambda (c) (char<= #\0 c #\9)) credit)
                 (<= (parse-integer credit) 1000000))
      (push "credit_limit" errors))
    (nreverse errors)))

(defun body-for (id v)
  (format nil "{\"id\":~D,\"name\":~A,\"email\":~A,\"phone\":~A,\"credit_limit\":~D,\"active\":~:[false~;true~],\"notes\":~A}"
          id (json-string (getf v :name)) (json-string (getf v :email)) (json-string (getf v :phone))
          (parse-integer (getf v :credit-limit)) (getf v :active) (json-string (getf v :notes))))

(defun record-values (c)
  "The six form values of a parsed customer record."
  (list :name (field c "name") :email (field c "email") :phone (field c "phone")
        :credit-limit (princ-to-string (field c "credit_limit"))
        :active (eq (field c "active") :true) :notes (field c "notes")))

(defun edit-values (edit)
  "The fields an edits-file object sets, as a plist (only those present)."
  (loop for (key . name) in '((:name . "name") (:email . "email") (:phone . "phone")
                              (:credit-limit . "credit_limit") (:active . "active") (:notes . "notes"))
        for (value present) = (multiple-value-list (field edit name))
        when present
          append (list key (if (eq key :active) (eq value :true) value))))

(defun escape-output (s)
  "\\ -> \\\\, newline -> \\n, tab -> \\t."
  (with-output-to-string (out)
    (loop for ch across s
          do (case ch
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Tab (write-string "\\t" out))
               (t (write-char ch out))))))

(defun hold-ms ()
  "BENCH_HOLD_MS as an integer, or NIL when it is unset or empty."
  (let ((v (sb-ext:posix-getenv "BENCH_HOLD_MS")))
    (and v (plusp (length v)) (parse-integer v :junk-allowed t))))

;;; ---- Win32 ----

(defmacro with-wide-string ((sap string) &body body)
  "Bind SAP to a pinned, zero-terminated UTF-16LE copy of STRING for the extent of BODY."
  (let ((octets (gensym)))
    `(let ((,octets (sb-ext:string-to-octets (concatenate 'string ,string (string (code-char 0)))
                                             :external-format :utf-16le)))
       (with-pinned-objects (,octets)
         (let ((,sap (vector-sap ,octets)))
           ,@body)))))

(defun null-sap () (int-sap 0))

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
  (define-alien-routine ("SetWindowTextW" set-window-text) int (hwnd system-area-pointer) (text system-area-pointer))
  (define-alien-routine ("GetWindowTextLengthW" get-window-text-length) int (hwnd system-area-pointer))
  (define-alien-routine ("GetWindowTextW" get-window-text) int (hwnd system-area-pointer) (buf system-area-pointer) (max int))
  (define-alien-routine ("GetStockObject" get-stock-object) system-area-pointer (id int))

  (defconstant +ws-overlappedwindow+ #x00CF0000)
  (defconstant +ws-child+ #x40000000)
  (defconstant +ws-visible+ #x10000000)
  (defconstant +ws-border+ #x00800000)
  (defconstant +ws-vscroll+ #x00200000)
  (defconstant +ws-tabstop+ #x00010000)
  (defconstant +es-multiline+ #x0004)
  (defconstant +es-autovscroll+ #x0040)
  (defconstant +es-autohscroll+ #x0080)
  (defconstant +es-wantreturn+ #x1000)
  (defconstant +bs-autocheckbox+ #x0003)
  (defconstant +lbs-notify+ #x0001)
  (defconstant +lbs-nointegralheight+ #x0100)
  (defconstant +wm-setredraw+ #x000B)
  (defconstant +wm-setfont+ #x0030)
  (defconstant +wm-timer+ #x0113)
  (defconstant +bm-getcheck+ #x00F0)
  (defconstant +bm-setcheck+ #x00F1)
  (defconstant +lb-addstring+ #x0180)
  (defconstant +lb-insertstring+ #x0181)
  (defconstant +lb-deletestring+ #x0182)
  (defconstant +lb-setcursel+ #x0186)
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
              until (and (= (sap-ref-32 (vector-sap msg) 8) +wm-timer+)   ; MSG.message
                         (sap= (sap-ref-sap (vector-sap msg) 0) hwnd)     ; MSG.hwnd
                         (= (sap-ref-64 (vector-sap msg) 16) #xB0D))      ; MSG.wParam: our timer
              do (translate-message (vector-sap msg))
                 (dispatch-message (vector-sap msg)))))
    (kill-timer hwnd #xB0D))

  (defun text-of (hwnd)
    (let* ((n (get-window-text-length hwnd))
           (buf (make-array (* 2 (1+ n)) :element-type '(unsigned-byte 8))))
      (with-pinned-objects (buf)
        (let ((got (get-window-text hwnd (vector-sap buf) (1+ n))))
          (sb-ext:octets-to-string buf :external-format :utf-16le :end (* 2 got))))))

  (defun set-text (hwnd text)
    (with-wide-string (s text) (set-window-text hwnd s)))

  (defun crlf-to-lf (s)
    (with-output-to-string (out)
      (loop for i from 0 below (length s)
            unless (and (char= (char s i) #\Return) (< (1+ i) (length s)) (char= (char s (1+ i)) #\Newline))
              do (write-char (char s i) out))))

  (defun lf-to-crlf (s)
    (with-output-to-string (out)
      (loop for ch across s
            do (when (char= ch #\Newline) (write-char #\Return out))
               (write-char ch out))))

  (defun item-text (box i)
    (let* ((n (send-message box +lb-gettextlen+ i 0))
           (buf (make-array (* 2 (1+ n)) :element-type '(unsigned-byte 8))))
      (with-pinned-objects (buf)
        (let ((got (send-message box +lb-gettext+ i (sap-int (vector-sap buf)))))
          (sb-ext:octets-to-string buf :external-format :utf-16le :end (* 2 got))))))

  (defstruct form window list id-label name email phone credit active notes)

  (defun make-ui (customers)
    (let ((hinst (get-module-handle (null-sap)))
          (wc (make-array 80 :element-type '(unsigned-byte 8) :initial-element 0))
          (rect (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0)))
      (with-wide-string (cls "BenchCustomers")
        (with-pinned-objects (wc)                                         ; WNDCLASSEXW
          (let ((p (vector-sap wc)))
            (setf (sap-ref-32 p 0) 80
                  (sap-ref-sap p 8) (alien-sap (extern-alien "DefWindowProcW" (function long-long)))
                  (sap-ref-sap p 24) hinst
                  (sap-ref-sap p 40) (load-cursor (null-sap) 32512)
                  (sap-ref-sap p 48) (int-sap 16)                         ; COLOR_BTNFACE+1
                  (sap-ref-sap p 64) cls)
            (when (zerop (register-class-ex p)) (error "RegisterClassExW failed"))))
        (with-pinned-objects (rect)                                       ; 800x600 client area
          (let ((p (vector-sap rect)))
            (setf (signed-sap-ref-32 p 8) 800 (signed-sap-ref-32 p 12) 600)
            (adjust-window-rect-ex p +ws-overlappedwindow+ 0 0)))
        (let* ((font (sap-int (get-stock-object 17)))                     ; DEFAULT_GUI_FONT
               (window (with-wide-string (title "Customers")
                         (flet ((r (i) (with-pinned-objects (rect) (signed-sap-ref-32 (vector-sap rect) (* 4 i)))))
                           (create-window-ex 0 cls title +ws-overlappedwindow+ #x-80000000 #x-80000000
                                             (- (r 2) (r 0)) (- (r 3) (r 1)) (null-sap) (null-sap) hinst (null-sap))))))
          (when (zerop (sap-int window)) (error "CreateWindowExW failed"))
          (flet ((child (class text style x y w h)
                   (let ((hwnd (with-wide-string (c class)
                                 (with-wide-string (s text)
                                   (create-window-ex 0 c s (logior +ws-child+ +ws-visible+ style) x y w h
                                                     window (null-sap) hinst (null-sap))))))
                     (when (zerop (sap-int hwnd)) (error "CreateWindowExW ~A failed" class))
                     (send-message hwnd +wm-setfont+ font 0)
                     hwnd)))
            (let ((edit-style (logior +ws-border+ +ws-tabstop+ +es-autohscroll+))
                  (list (child "LISTBOX" "" (logior +ws-vscroll+ +ws-border+ +lbs-notify+ +lbs-nointegralheight+)
                               8 8 300 584)))
              (loop for (text y) in '(("Id" 12) ("Name" 44) ("Email" 76) ("Phone" 108) ("Credit limit" 140) ("Notes" 204))
                    do (child "STATIC" text 0 320 y 100 22))
              ;; fill with redraw off and the storage preallocated (as ui-list does)
              (send-message list +wm-setredraw+ 0 0)
              (send-message list +lb-initstorage+ (length customers) (* 64 (length customers)))
              (dolist (c customers)
                (with-wide-string (s (format nil "~D ~A" (field c "id") (field c "name")))
                  (send-message list +lb-addstring+ 0 (sap-int s))))
              (send-message list +wm-setredraw+ 1 0)
              (prog1 (make-form :window window :list list
                                :id-label (child "STATIC" "" 0 430 12 350 22)
                                :name (child "EDIT" "" edit-style 430 40 350 24)
                                :email (child "EDIT" "" edit-style 430 72 350 24)
                                :phone (child "EDIT" "" edit-style 430 104 350 24)
                                :credit (child "EDIT" "" edit-style 430 136 350 24)
                                :active (child "BUTTON" "Active" (logior +bs-autocheckbox+ +ws-tabstop+) 430 168 200 24)
                                :notes (child "EDIT" "" (logior edit-style +es-multiline+ +es-autovscroll+
                                                                +es-wantreturn+ +ws-vscroll+)
                                              430 200 350 200))
                (child "BUTTON" "Save" +ws-tabstop+ 680 412 100 28))))))))

  (defun select-item (f id)
    (send-message (form-list f) +lb-setcursel+ (1- id) 0))              ; also scrolls it into view

  (defun set-fields (f v)
    "Set the widgets for the fields present in plist V."
    (loop for (key value) on v by #'cddr
          do (case key
               (:name (set-text (form-name f) value))
               (:email (set-text (form-email f) value))
               (:phone (set-text (form-phone f) value))
               (:credit-limit (set-text (form-credit f) value))
               (:active (send-message (form-active f) +bm-setcheck+ (if value 1 0) 0))
               (:notes (set-text (form-notes f) (lf-to-crlf value))))))

  (defun read-form (f)
    (list :name (text-of (form-name f)) :email (text-of (form-email f)) :phone (text-of (form-phone f))
          :credit-limit (text-of (form-credit f))
          :active (= 1 (send-message (form-active f) +bm-getcheck+ 0 0))
          :notes (crlf-to-lf (text-of (form-notes f)))))

  (defun relabel (f id name)
    (send-message (form-list f) +lb-deletestring+ (1- id) 0)
    (with-wide-string (s (format nil "~D ~A" id name))
      (send-message (form-list f) +lb-insertstring+ (1- id) (sap-int s)))
    (select-item f id))

  (defun show-ui (f)
    (show-window (form-window f) 1)                                       ; SW_SHOWNORMAL
    (update-window (form-window f))                                       ; returns after WM_PAINT
    (pump-messages))                                                      ; child controls paint too

  (defun settle-ui (f) (declare (ignore f)) (pump-messages))
  (defun set-id-label (f text) (set-text (form-id-label f) text))
  (defun id-label-text (f) (text-of (form-id-label f)))
  (defun window-title (f) (text-of (form-window f)))
  (defun item-count (f) (send-message (form-list f) +lb-getcount+ 0 0))
  (defun item-text-at (f index) (item-text (form-list f) index))
  (defun hold-ui (f ms) (hold-window (form-window f) ms))
  (defun close-ui (f)
    (destroy-window (form-window f))
    (pump-messages)))

#+darwin
(progn
  (load-shared-object "/usr/lib/libobjc.A.dylib")
  (load-shared-object "/System/Library/Frameworks/AppKit.framework/AppKit")

  (define-alien-routine ("objc_getClass" objc-class) system-area-pointer (name c-string))
  (define-alien-routine ("sel_registerName" selector) system-area-pointer (name c-string))

  (defmacro send (return-type object selector &rest args)
    "[OBJECT SELECTOR ...] through objc_msgSend called with the method's exact prototype; ARGS
alternate alien types and values (an NSRect is passed as its four doubles)."
    (let ((types (loop for (type) on args by #'cddr collect type))
          (values (loop for (nil value) on args by #'cddr collect value)))
      `(alien-funcall (sap-alien (foreign-symbol-sap "objc_msgSend" nil)
                                 (function ,return-type system-area-pointer system-area-pointer ,@types))
                      ,object (selector ,selector) ,@values)))

  (defun ns-string (string)
    "An NSString from a Lisp string (passed as explicit UTF-8 bytes)."
    (let ((octets (sb-ext:string-to-octets string :external-format :utf-8 :null-terminate t)))
      (with-pinned-objects (octets)
        (send system-area-pointer (objc-class "NSString") "stringWithUTF8String:"
              system-area-pointer (vector-sap octets)))))

  (defun lisp-string (ns-string)
    (let* ((p (send system-area-pointer ns-string "UTF8String"))
           (n (loop for i from 0 until (zerop (sap-ref-8 p i)) finally (return i)))
           (octets (make-array n :element-type '(unsigned-byte 8))))
      (dotimes (i n) (setf (aref octets i) (sap-ref-8 p i)))
      (sb-ext:octets-to-string octets :external-format :utf-8)))

  (defun alloc (class) (send system-area-pointer (objc-class class) "alloc"))

  (defun set-frame (view x top w h)
    "Place VIEW at X, TOP (measured from the top of the 800x600 content view)."
    (send void view "setFrame:" double-float (coerce x 'double-float) double-float (coerce (- 600 top h) 'double-float)
          double-float (coerce w 'double-float) double-float (coerce h 'double-float)))

  (defstruct form app window content table controller id-label name email phone credit active notes)

  (defun make-ui (customers)
    (let* ((app (send system-area-pointer (objc-class "NSApplication") "sharedApplication"))
           (window (progn
                     (send boolean app "setActivationPolicy:" long 0)   ; NSApplicationActivationPolicyRegular
                     (send void app "finishLaunching")
                     (send system-area-pointer (alloc "NSWindow") "initWithContentRect:styleMask:backing:defer:"
                           double-float 0d0 double-float 0d0 double-float 800d0 double-float 600d0
                           unsigned-long 15 unsigned-long 2 boolean nil)))
           (content (send system-area-pointer window "contentView"))
           (array (send system-area-pointer (objc-class "NSMutableArray") "arrayWithCapacity:"
                        unsigned-long (length customers)))
           (table (send system-area-pointer (alloc "NSTableView") "initWithFrame:"
                        double-float 0d0 double-float 0d0 double-float 300d0 double-float 584d0))
           (column (send system-area-pointer (alloc "NSTableColumn") "initWithIdentifier:"
                         system-area-pointer (ns-string "item")))
           (scroll (send system-area-pointer (alloc "NSScrollView") "initWithFrame:"
                         double-float 0d0 double-float 0d0 double-float 300d0 double-float 584d0)))
      (send void window "setTitle:" system-area-pointer (ns-string "Customers"))
      (flet ((add (view x top w h) (set-frame view x top w h) (send void content "addSubview:" system-area-pointer view) view)
             (label (text) (send system-area-pointer (objc-class "NSTextField") "labelWithString:"
                                 system-area-pointer (ns-string text)))
             (edit-field () (send system-area-pointer (objc-class "NSTextField") "textFieldWithString:"
                             system-area-pointer (ns-string ""))))
        ;; the list: an NSTableView whose column is bound to an NSArrayController (as in ui-list)
        (dolist (c customers)
          (send void array "addObject:" system-area-pointer
                (ns-string (format nil "~D ~A" (field c "id") (field c "name")))))
        (let ((controller (send system-area-pointer (alloc "NSArrayController") "initWithContent:"
                                system-area-pointer array)))
          (send void column "setWidth:" double-float 280d0)
          (send void table "addTableColumn:" system-area-pointer column)
          (send void table "setHeaderView:" system-area-pointer (null-sap))
          (send void column "bind:toObject:withKeyPath:options:"
                system-area-pointer (ns-string "value") system-area-pointer controller
                system-area-pointer (ns-string "arrangedObjects.self") system-area-pointer (null-sap))
          (send void scroll "setHasVerticalScroller:" boolean t)
          (send void scroll "setDocumentView:" system-area-pointer table)
          (add scroll 8 8 300 584)
          (loop for (text top) in '(("Id" 12) ("Name" 44) ("Email" 76) ("Phone" 108) ("Credit limit" 140) ("Notes" 204))
                do (add (label text) 320 top 100 22))
          ;; the notes: a multi-line NSTextView in a scroll view
          (let ((notes (send system-area-pointer (alloc "NSTextView") "initWithFrame:"
                             double-float 0d0 double-float 0d0 double-float 350d0 double-float 200d0))
                (notes-scroll (send system-area-pointer (alloc "NSScrollView") "initWithFrame:"
                                    double-float 0d0 double-float 0d0 double-float 350d0 double-float 200d0)))
            (send void notes-scroll "setHasVerticalScroller:" boolean t)
            (send void notes-scroll "setDocumentView:" system-area-pointer notes)
            (add notes-scroll 430 200 350 200)
            (add (send system-area-pointer (objc-class "NSButton") "buttonWithTitle:target:action:"
                       system-area-pointer (ns-string "Save") system-area-pointer (null-sap) system-area-pointer (null-sap))
                 680 412 100 28)
            (make-form :app app :window window :content content :table table :controller controller
                       :id-label (add (label "") 430 12 350 22)
                       :name (add (edit-field) 430 40 350 24)
                       :email (add (edit-field) 430 72 350 24)
                       :phone (add (edit-field) 430 104 350 24)
                       :credit (add (edit-field) 430 136 350 24)
                       :active (add (send system-area-pointer (objc-class "NSButton") "checkboxWithTitle:target:action:"
                                          system-area-pointer (ns-string "Active")
                                          system-area-pointer (null-sap) system-area-pointer (null-sap))
                                    430 168 200 24)
                       :notes notes))))))

  (defun show-ui (f)
    (send void (form-window f) "makeKeyAndOrderFront:" system-area-pointer (null-sap))
    (send void (form-window f) "display"))                                ; draws the window now

  (defun settle-ui (f) (send void (form-window f) "displayIfNeeded"))

  (defun select-item (f id)
    (send void (form-table f) "selectRowIndexes:byExtendingSelection:"
          system-area-pointer (send system-area-pointer (objc-class "NSIndexSet") "indexSetWithIndex:"
                                    unsigned-long (1- id))
          boolean nil)
    (send void (form-table f) "scrollRowToVisible:" long (1- id)))

  (defun set-text (view text) (send void view "setStringValue:" system-area-pointer (ns-string text)))
  (defun text-of (view) (lisp-string (send system-area-pointer view "stringValue")))

  (defun set-fields (f v)
    "Set the widgets for the fields present in plist V."
    (loop for (key value) on v by #'cddr
          do (case key
               (:name (set-text (form-name f) value))
               (:email (set-text (form-email f) value))
               (:phone (set-text (form-phone f) value))
               (:credit-limit (set-text (form-credit f) value))
               (:active (send void (form-active f) "setState:" long (if value 1 0)))
               (:notes (send void (form-notes f) "setString:" system-area-pointer (ns-string value))))))

  (defun read-form (f)
    (list :name (text-of (form-name f)) :email (text-of (form-email f)) :phone (text-of (form-phone f))
          :credit-limit (text-of (form-credit f))
          :active (= 1 (send long (form-active f) "state"))
          :notes (lisp-string (send system-area-pointer (form-notes f) "string"))))

  (defun relabel (f id name)
    "Replace the list row of ID through the array controller (remove + insert at its index)."
    (send void (form-controller f) "removeObjectAtArrangedObjectIndex:" unsigned-long (1- id))
    (send void (form-controller f) "insertObject:atArrangedObjectIndex:"
          system-area-pointer (ns-string (format nil "~D ~A" id name)) unsigned-long (1- id))
    (select-item f id))

  (defun set-id-label (f text) (set-text (form-id-label f) text))
  (defun id-label-text (f) (text-of (form-id-label f)))
  (defun window-title (f) (lisp-string (send system-area-pointer (form-window f) "title")))
  (defun item-count (f) (send long (form-table f) "numberOfRows"))
  (defun item-text-at (f row)
    (lisp-string (send system-area-pointer
                       (send system-area-pointer (form-table f) "preparedCellAtColumn:row:" long 0 long row)
                       "stringValue")))

  (defun hold-ui (f ms)
    "Screenshots only: run the AppKit event loop for MS milliseconds."
    (let ((until (send system-area-pointer (objc-class "NSDate") "dateWithTimeIntervalSinceNow:"
                       double-float (/ ms 1000d0)))
          (mode (ns-string "kCFRunLoopDefaultMode")))
      (loop for event = (send system-area-pointer (form-app f) "nextEventMatchingMask:untilDate:inMode:dequeue:"
                              unsigned-long-long #xFFFFFFFFFFFFFFFF system-area-pointer until
                              system-area-pointer mode boolean t)
            until (zerop (sap-int event))                                ; nil: the date has passed
            do (send void (form-app f) "sendEvent:" system-area-pointer event))))

  (defun close-ui (f) (send void (form-window f) "close")))

;;; ---- the flow (both platforms) ----

(defun run (port customers edits)
  (let* ((f (make-ui customers))
         (a (field edits "a")) (b (field edits "b"))
         (aid (field a "id")) (bid (field b "id"))
         a-errors a-status b-status)
    (show-ui f)
    (flet ((save (id via)
             (let ((v (read-form f)))
               (when (validate v) (error "customer ~D: valid edit failed validation" id))
               (prog1 (if (eq via :client)
                          (client-request :put port (format nil "/customers/~D" id) (body-for id v))
                          (raw-request port "PUT" (format nil "/customers/~D" id) (body-for id v)))
                 (relabel f id (getf v :name))))))
      ;; customer A
      (select-item f aid)
      (set-id-label f (princ-to-string aid))
      (set-fields f (record-values (nth (1- aid) customers)))
      (set-fields f (edit-values (field a "invalid")))
      (setf a-errors (validate (read-form f)))
      (set-fields f (edit-values (field a "valid")))
      (setf a-status (save aid :client))
      ;; customer B: loaded again from the server
      (select-item f bid)
      (multiple-value-bind (status body) (raw-request port "GET" (format nil "/customers/~D" bid))
        (unless (= status 200) (error "GET /customers/~D: status ~D" bid status))
        (let ((record (parse-json body)))
          (set-id-label f (princ-to-string (field record "id")))
          (set-fields f (record-values record))))
      (set-fields f (edit-values (field b "valid")))
      (setf b-status (save bid :raw)))
    (settle-ui f)
    ;; read everything back from the widgets
    (let ((v (read-form f)))
      (dolist (line (list (format nil "window=~A" (window-title f))
                          (format nil "customers=~D" (item-count f))
                          (format nil "a.id=~D" aid)
                          (format nil "a.errors=~{~A~^,~}" a-errors)
                          (format nil "a.status=~D" a-status)
                          (format nil "b.id=~D" bid)
                          (format nil "b.status=~D" b-status)
                          (format nil "list.a=~A" (item-text-at f (1- aid)))
                          (format nil "list.b=~A" (item-text-at f (1- bid)))
                          (format nil "form.id=~A" (id-label-text f))
                          (format nil "form.name=~A" (getf v :name))
                          (format nil "form.email=~A" (getf v :email))
                          (format nil "form.phone=~A" (getf v :phone))
                          (format nil "form.credit_limit=~A" (getf v :credit-limit))
                          (format nil "form.active=~:[false~;true~]" (getf v :active))
                          (format nil "form.notes=~A" (getf v :notes))))
        (write-line (escape-output line))))
    (finish-output)
    ;; Screenshots only (bench shots): keep the window up with the event loop running.
    (let ((ms (hold-ms)))
      (when ms (hold-ui f ms)))
    (close-ui f)))

(defun cl-user::main ()
  (let* ((args (rest sb-ext:*posix-argv*))
         (port (parse-integer (first args)))
         (edits (parse-json (with-open-file (in (second args) :external-format :utf-8)
                              (let* ((s (make-string (file-length in))) (n (read-sequence s in))) (subseq s 0 n))))))
    (multiple-value-bind (status body) (client-request :get port "/customers")
      (unless (= status 200) (error "GET /customers: status ~D" status))
      (let ((customers (field (parse-json body) "customers")))
        (sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact :underflow)
          (run port customers edits))))))

#-bench-image (cl-user::main)
