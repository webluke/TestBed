;;;; Task: biz-desktop - customer records desktop client: load customers from the records server,
;;;; show them in a list and an edit form, validate and save two edits, read the widgets back.
;;;;
;;;; Third-party variant "gui-mcclim": McCLIM (Quicklisp 2026-11-29) with its CLX backend (see
;;;; ui-window.lisp), so the program runs where an X server is (Linux/WSLg, XQuartz on macOS); the
;;;; stdlib row's raw Win32/AppKit code has no Linux version. The window is an application frame
;;;; "Customers": a LIST-PANE gadget (one "<id> <name>" item per customer, :EXCLUSIVE) in a
;;;; SCROLLING pane on the left; on the right LABEL-PANEs, TEXT-FIELD gadgets for name, email,
;;;; phone and credit limit, a TOGGLE-BUTTON for "Active", a TEXT-EDITOR for the multi-line notes
;;;; and a Save PUSH-BUTTON. Widgets are set and read through GADGET-VALUE (LABEL-PANE-LABEL for
;;;; the id label); a list item is renamed by replacing the list pane's item sequence and
;;;; selecting it again. The frame's own top-level function (see ui-window.lisp) runs the stdlib
;;;; row's flow: it dispatches events until the list has been painted, then edits, saves and
;;;; reads back, dispatching pending events between the steps.
;;;;
;;;; HTTP and JSON are the stdlib row's: SBCL has no HTTP client, so both customers use
;;;; hand-written HTTP/1.1 ("Connection: close", Content-Length bodies) on SB-BSD-SOCKETS, and
;;;; JSON is parsed and written by small hand-written routines. (The net-dexador variant replaces
;;;; the client path with Dexador; it keeps the stdlib GUI.) With BENCH_HOLD_MS set (screenshots
;;;; only) the window stays up after the output with events being dispatched.
;;;;
;;;; Built into an executable image after env.lisp has loaded the project-local Quicklisp (see
;;;; ui-window.lisp).

(require :sb-bsd-sockets)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :mcclim :silent t))

(defpackage :bench-biz (:use :clim-lisp :clim))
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

;;; ---- raw HTTP/1.1 over a TCP socket ----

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

;;; ---- McCLIM ----

(defvar *painted* nil)
(defvar *items* #() "The list items when the frame is made: \"<id> <name>\" per customer.")
(defvar *run* nil "The flow, called by the frame's top-level function.")

(defclass bench-list (climi::generic-list-pane) ()
  (:documentation "McCLIM's list pane, noting its first repaint."))

(defmethod handle-repaint :after ((pane bench-list) region)
  (declare (ignore region))
  (medium-finish-output (sheet-medium pane))
  (setf *painted* t))

(defun dispatch-events (frame &key (until (constantly nil)) ms)
  "Read and handle the frame's events until UNTIL returns true or MS milliseconds have passed."
  (let ((sheet (frame-top-level-sheet frame))
        (end (and ms (+ (get-internal-real-time) (* ms (/ internal-time-units-per-second 1000))))))
    (loop until (or (funcall until) (and end (>= (get-internal-real-time) end)))
          do (let ((event (clime:event-read-with-timeout sheet :timeout 0.02)))
               (when event (handle-event (event-sheet event) event))))))

(defun dispatch-pending (frame)
  "Handle the events already queued for FRAME."
  (loop for event = (event-read-no-hang (frame-top-level-sheet frame))
        while event
        do (handle-event (event-sheet event) event)))

(defun field-label (text) (make-pane 'label-pane :label text))

(define-application-frame customers-window ()
  ()
  (:pretty-name "Customers")
  (:panes
   (items (make-pane 'bench-list :items *items* :mode :exclusive))
   (id-label (make-pane 'label-pane :label ""))
   (name (make-pane 'text-field :value "" :width 350))
   (email (make-pane 'text-field :value "" :width 350))
   (phone (make-pane 'text-field :value "" :width 350))
   (credit (make-pane 'text-field :value "" :width 350))
   (active (make-pane 'toggle-button :label "Active" :indicator-type :some-of))
   (notes (make-pane 'text-editor :value "" :ncolumns 40 :nlines 10))
   (save (make-pane 'push-button :label "Save")))
  (:layouts
   (default
    (horizontally (:x-spacing 12)
      (scrolling (:width 300) items)
      (spacing (:thickness 12)
        (tabling (:y-spacing 8 :x-spacing 12)
          (list (field-label "Id") id-label)
          (list (field-label "Name") name)
          (list (field-label "Email") email)
          (list (field-label "Phone") phone)
          (list (field-label "Credit limit") credit)
          (list (field-label "") active)
          (list (field-label "Notes") notes)
          (list (field-label "") save))))))
  (:geometry :width 800 :height 600)
  (:top-level (bench-top-level)))

(defun bench-top-level (frame &key &allow-other-keys)
  (declare (ignore frame))
  (funcall *run*))

(defstruct form frame list id-label name email phone credit active notes)

(defun make-ui (customers)
  (declare (ignore customers))                       ; already the list's items (*ITEMS*)
  (let ((fr *application-frame*))
    (flet ((pane (name) (find-pane-named fr name)))
      (make-form :frame fr :list (pane 'items) :id-label (pane 'id-label)
                 :name (pane 'name) :email (pane 'email) :phone (pane 'phone) :credit (pane 'credit)
                 :active (pane 'active) :notes (pane 'notes)))))

(defun show-ui (f) (dispatch-events (form-frame f) :until (lambda () *painted*)))
(defun settle-ui (f) (dispatch-pending (form-frame f)))

(defun list-items (f) (climi::list-pane-items (form-list f)))

(defun select-item (f id)
  (let ((list (form-list f)))
    (setf (gadget-value list) (elt (list-items f) (1- id)))
    (scroll-extent list 0 (* (1- id) (climi::generic-list-pane-item-height list)))))

(defun set-fields (f v)
  "Set the widgets for the fields present in plist V."
  (loop for (key value) on v by #'cddr
        do (case key
             (:name (setf (gadget-value (form-name f)) value))
             (:email (setf (gadget-value (form-email f)) value))
             (:phone (setf (gadget-value (form-phone f)) value))
             (:credit-limit (setf (gadget-value (form-credit f)) value))
             (:active (setf (gadget-value (form-active f)) (and value t)))
             (:notes (setf (gadget-value (form-notes f)) value))))
  (dispatch-pending (form-frame f)))

(defun read-form (f)
  (list :name (gadget-value (form-name f)) :email (gadget-value (form-email f))
        :phone (gadget-value (form-phone f)) :credit-limit (gadget-value (form-credit f))
        :active (and (gadget-value (form-active f)) t) :notes (gadget-value (form-notes f))))

(defun relabel (f id name)
  (let ((items (copy-seq (coerce (list-items f) 'vector))))
    (setf (aref items (1- id)) (format nil "~D ~A" id name)
          (climi::list-pane-items (form-list f)) items))
  (select-item f id))

(defun set-id-label (f text) (setf (clime:label-pane-label (form-id-label f)) text))
(defun id-label-text (f) (clime:label-pane-label (form-id-label f)))
(defun window-title (f) (frame-pretty-name (form-frame f)))
(defun item-count (f) (length (list-items f)))
(defun item-text-at (f index) (elt (list-items f) index))
(defun hold-ui (f ms) (dispatch-events (form-frame f) :ms ms))
(defun close-ui (f) (declare (ignore f)))           ; returning from the top level closes the frame

;;; ---- the flow (the stdlib row's) ----

(defun run (port customers edits)
  (let* ((f (make-ui customers))
         (a (field edits "a")) (b (field edits "b"))
         (aid (field a "id")) (bid (field b "id"))
         a-errors a-status b-status)
    (show-ui f)
    (flet ((save (id)
             (let ((v (read-form f)))
               (when (validate v) (error "customer ~D: valid edit failed validation" id))
               (prog1 (raw-request port "PUT" (format nil "/customers/~D" id) (body-for id v))
                 (relabel f id (getf v :name))))))
      ;; customer A
      (select-item f aid)
      (set-id-label f (princ-to-string aid))
      (set-fields f (record-values (nth (1- aid) customers)))
      (set-fields f (edit-values (field a "invalid")))
      (setf a-errors (validate (read-form f)))
      (set-fields f (edit-values (field a "valid")))
      (setf a-status (save aid))
      ;; customer B: loaded again from the server
      (select-item f bid)
      (multiple-value-bind (status body) (raw-request port "GET" (format nil "/customers/~D" bid))
        (unless (= status 200) (error "GET /customers/~D: status ~D" bid status))
        (let ((record (parse-json body)))
          (set-id-label f (princ-to-string (field record "id")))
          (set-fields f (record-values record))))
      (set-fields f (edit-values (field b "valid")))
      (setf b-status (save bid)))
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
  (let* ((args (rest sb-ext:*posix-argv*))
         (port (parse-integer (first args)))
         (edits (parse-json (with-open-file (in (second args) :external-format :utf-8)
                              (let* ((s (make-string (file-length in))) (n (read-sequence s in))) (subseq s 0 n))))))
    (multiple-value-bind (status body) (raw-request port "GET" "/customers")
      (unless (= status 200) (error "GET /customers: status ~D" status))
      (let ((customers (field (parse-json body) "customers")))
        (setf *items* (map 'vector (lambda (c) (format nil "~D ~A" (field c "id") (field c "name"))) customers)
              *run* (lambda () (run port customers edits)))
        (run-frame-top-level (make-application-frame 'customers-window)))))
  (finish-output)
  (sb-ext:exit :code 0 :abort t))

#-bench-image (cl-user::main)
