;;;; Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
;;;; urlencoded posts, 303 after a save, 422 with errors).
;;;;
;;;; Third-party variant "web-hunchentoot": Hunchentoot 1.3.1 (Quicklisp 2026-11-29, built with
;;;; :HUNCHENTOOT-NO-SSL) instead of the stdlib row's hand-written server on SB-BSD-SOCKETS. Its
;;;; default taskmaster serves each connection in its own thread; an ACCEPTOR subclass routes in
;;;; ACCEPTOR-DISPATCH-REQUEST on the method and the raw request target (exact paths, a decimal
;;;; id that exists). Query strings and urlencoded bodies are decoded by Hunchentoot
;;;; (GET-PARAMETERS* / POST-PARAMETERS*, UTF-8 as the default external format); when a key
;;;; repeats, the last value wins, as the spec asks. Pages, JSON loading, validation and the
;;;; customer vector under one mutex are the stdlib row's code; bodies are returned as UTF-8
;;;; octets with the exact Content-Type. /shutdown signals a semaphore; the main thread stops the
;;;; acceptor softly (after the "bye" response has been written) and exits with code 0.
;;;;
;;;; Built into an executable image after env.lisp has loaded the project-local Quicklisp (see
;;;; http.lisp).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :hunchentoot :silent t))

(declaim (optimize (speed 1) (safety 1)))

(defconstant +page-size+ 50)

(defstruct customer id name email phone credit-limit active notes)

(defvar *customers* #() "Vector of CUSTOMER structs; index = id - 1.")
(defvar *lock* (sb-thread:make-mutex :name "customers"))

;;; ---- JSON (only what the customers file needs: objects, arrays, strings, integers, booleans) ----

(defun parse-json (text)
  "Objects -> alists with string keys, arrays -> lists, true/false/null -> :TRUE/:FALSE/:NULL."
  (let ((pos 0) (len (length text)))
    (labels ((fail (msg) (error "invalid JSON at ~D: ~A" pos msg))
             (peek () (if (< pos len) (char text pos) (code-char 0)))
             (skip-ws () (loop while (and (< pos len) (member (char text pos) '(#\Space #\Newline #\Return #\Tab)))
                               do (incf pos)))
             (expect (ch) (unless (char= (peek) ch) (fail (format nil "expected ~C" ch))) (incf pos))
             (value ()
               (skip-ws)
               (let ((ch (peek)))
                 (cond ((char= ch #\{) (incf pos) (members #\} (lambda () (let ((k (progn (skip-ws) (expect #\") (str))))
                                                                         (skip-ws) (expect #\:) (cons k (value))))))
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

(defun field (alist key) (cdr (assoc key alist :test #'string=)))

(defun load-customers (path)
  (let* ((text (with-open-file (in path :external-format :utf-8)
                 (let* ((s (make-string (file-length in))) (n (read-sequence s in))) (subseq s 0 n))))
         (list (field (parse-json text) "customers")))
    (map 'vector (lambda (c)
                   (make-customer :id (field c "id") :name (field c "name") :email (field c "email")
                                  :phone (field c "phone") :credit-limit (field c "credit_limit")
                                  :active (eq (field c "active") :true) :notes (field c "notes")))
         list)))

;;; ---- HTML, forms, validation ----

(defun html-escape (s)
  (with-output-to-string (out)
    (loop for ch across s
          do (case ch
               (#\& (write-string "&amp;" out))
               (#\< (write-string "&lt;" out))
               (#\> (write-string "&gt;" out))
               (#\" (write-string "&quot;" out))
               (#\' (write-string "&#x27;" out))
               (t (write-char ch out))))))

(defun all-digits-p (s)
  (and (plusp (length s)) (every (lambda (c) (char<= #\0 c #\9)) s)))

(defun validate (name email credit)
  "The failing fields, in the order name, email, credit_limit (rules shared with biz-desktop)."
  (let ((errors '())
        (at (position #\@ email)))
    (unless (<= 1 (length name) 100)                  ; LENGTH counts code points
      (push "name" errors))
    (unless (and (= (count #\@ email) 1) (>= at 1)
                 (let ((domain (subseq email (1+ at))))
                   (and (> (length domain) 2) (find #\. domain :start 1 :end (1- (length domain))))))
      (push "email" errors))
    (unless (and (<= 1 (length credit) 7) (all-digits-p credit) (<= (parse-integer credit) 1000000))
      (push "credit_limit" errors))
    (nreverse errors)))

(defparameter *messages*
  '(("name" . "Name must be 1 to 100 characters.")
    ("email" . "Email must look like name@example.com.")
    ("credit_limit" . "Credit limit must be a whole number from 0 to 1000000.")))

(defun list-page (page pages)
  (let ((chunk (sb-thread:with-mutex (*lock*)
                 (subseq *customers* (* +page-size+ (1- page)) (min (* +page-size+ page) (length *customers*))))))
    (with-output-to-string (s)
      (format s "<!DOCTYPE html>~%<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>~%<h1>Customers</h1>~%")
      (format s "<table data-page=\"~D\" data-pages=\"~D\" data-total=\"~D\">~%" page pages (length *customers*))
      (format s "<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>~%")
      (loop for c across chunk
            do (format s "<tr data-id=\"~D\"><td data-field=\"name\">~A</td><td data-field=\"email\">~A</td><td data-field=\"credit_limit\">~D</td><td data-field=\"active\">~A</td><td><a href=\"/customers/~D/edit\">Edit</a></td></tr>~%"
                       (customer-id c) (html-escape (customer-name c)) (html-escape (customer-email c))
                       (customer-credit-limit c) (if (customer-active c) "yes" "no") (customer-id c)))
      (format s "</table>~%<p>")
      (when (> page 1) (format s "<a href=\"/?page=~D\">Previous</a> " (1- page)))
      (when (< page pages) (format s "<a href=\"/?page=~D\">Next</a>" (1+ page)))
      (format s "</p>~%</body></html>~%"))))

(defun edit-page (id values &key saved errors)
  "VALUES: plist :name :email :phone :credit-limit (text) :active (boolean) :notes."
  (with-output-to-string (s)
    (format s "<!DOCTYPE html>~%<html><head><meta charset=\"utf-8\"><title>Edit customer ~D</title></head><body>~%<h1>Customer ~D</h1>~%" id id)
    (when saved (format s "<p data-saved=\"1\">Saved</p>~%"))
    (when errors
      (format s "<ul data-errors=\"~D\">~%" (length errors))
      (dolist (f errors) (format s "<li data-error=\"~A\">~A</li>~%" f (cdr (assoc f *messages* :test #'string=))))
      (format s "</ul>~%"))
    (format s "<form method=\"post\" action=\"/customers/~D\">~%" id)
    (loop for (label name key) in '(("Name" "name" :name) ("Email" "email" :email) ("Phone" "phone" :phone)
                                    ("Credit limit" "credit_limit" :credit-limit))
          do (format s "<label>~A <input type=\"text\" name=\"~A\" value=\"~A\"></label><br>~%"
                     label name (html-escape (getf values key))))
    (format s "<label><input type=\"checkbox\" name=\"active\" value=\"1\"~:[~; checked~]> Active</label><br>~%"
            (getf values :active))
    (format s "<label>Notes <textarea name=\"notes\">~A</textarea></label><br>~%" (html-escape (getf values :notes)))
    (format s "<button type=\"submit\">Save</button>~%</form>~%<p><a href=\"/\">Back to the list</a></p>~%</body></html>~%")))

(defun record-values (c)
  (list :name (customer-name c) :email (customer-email c) :phone (customer-phone c)
        :credit-limit (princ-to-string (customer-credit-limit c)) :active (customer-active c)
        :notes (customer-notes c)))

;;; ---- Hunchentoot ----

(defclass bench-acceptor (hunchentoot:acceptor) ()
  (:documentation "Routes every request in ACCEPTOR-DISPATCH-REQUEST on the raw request target."))

(defvar *stop* (sb-thread:make-semaphore :name "shutdown"))

(defun reply (status content-type body &key location)
  "Set the status and headers of the current reply and return BODY as UTF-8 octets. Octets, not a
string: for a string body Hunchentoot appends \"; charset=...\" to a text/* content type."
  (setf (hunchentoot:return-code*) status
        (hunchentoot:content-type*) content-type)
  (when location (setf (hunchentoot:header-out :location) location))
  (sb-ext:string-to-octets body :external-format :utf-8))

(defun serve (make-acceptor)
  "Start the acceptor, wait for /shutdown, stop softly (Hunchentoot waits until the requests in
progress, the /shutdown one included, have been answered) and exit with code 0."
  (setf hunchentoot:*hunchentoot-default-external-format* (flex:make-external-format :utf-8 :eol-style :lf))
  (let ((acceptor (funcall make-acceptor)))
    (hunchentoot:start acceptor)
    (sb-thread:wait-on-semaphore *stop*)
    (hunchentoot:stop acceptor :soft t)
    (finish-output)
    (sb-ext:exit :code 0 :abort t)))

(defun make-bench-acceptor (port)
  (make-instance 'bench-acceptor :address "127.0.0.1" :port port
                                 :access-log-destination nil :message-log-destination *error-output*))

(defun last-param (alist key &optional default)
  "The value of the last KEY in a Hunchentoot parameter alist, or DEFAULT."
  (let ((pair (find key alist :key #'car :test #'string= :from-end t)))
    (if pair (or (cdr pair) "") default)))

(defun customer-by-id-text (text)
  "The customer id for a path segment of ASCII digits naming an existing customer, else NIL."
  (when (all-digits-p text)
    (let ((id (parse-integer text)))
      (and (<= 1 id (length *customers*)) id))))

(defmethod hunchentoot:acceptor-dispatch-request ((acceptor bench-acceptor) request)
  (let* ((method (symbol-name (hunchentoot:request-method request)))
         (target (hunchentoot:request-uri request))
         (q (position #\? target))
         (path (subseq target 0 q))
         (segs (loop for start = 0 then (1+ slash)
                     for slash = (position #\/ path :start start)
                     collect (subseq path start slash)
                     while slash)))
    (flet ((not-found () (reply 404 "text/plain" "Not Found"))
           (html (status text) (reply status "text/html; charset=utf-8" text)))
      (cond
        ((string= method "GET")
         (cond
           ((string= path "/")
            (let* ((pages (ceiling (length *customers*) +page-size+))
                   (p (last-param (hunchentoot:get-parameters request) "page" "1")))
              (if (and (all-digits-p p) (<= 1 (parse-integer p) pages))
                  (html 200 (list-page (parse-integer p) pages))
                  (not-found))))
           ((string= path "/shutdown")
            (sb-thread:signal-semaphore *stop*)
            (reply 200 "text/plain" "bye"))
           ((and (= (length segs) 4) (string= (second segs) "customers") (string= (fourth segs) "edit"))
            (let ((id (customer-by-id-text (third segs))))
              (if id
                  (html 200 (edit-page id (record-values (sb-thread:with-mutex (*lock*) (aref *customers* (1- id))))
                                       :saved (equal (last-param (hunchentoot:get-parameters request) "saved") "1")))
                  (not-found))))
           (t (not-found))))
        ((and (string= method "POST") (= (length segs) 3) (string= (second segs) "customers") (null q))
         (let ((id (customer-by-id-text (third segs))))
           (if (null id)
               (not-found)
               (let* ((form (hunchentoot:post-parameters request))
                      (values (list :name (last-param form "name" "") :email (last-param form "email" "")
                                    :phone (last-param form "phone" "") :credit-limit (last-param form "credit_limit" "")
                                    :active (and (assoc "active" form :test #'string=) t)
                                    :notes (last-param form "notes" "")))
                      (errors (validate (getf values :name) (getf values :email) (getf values :credit-limit))))
                 (if errors
                     (html 422 (edit-page id values :errors errors))
                     (progn
                       (sb-thread:with-mutex (*lock*)
                         (setf (aref *customers* (1- id))
                               (make-customer :id id :name (getf values :name) :email (getf values :email)
                                              :phone (getf values :phone)
                                              :credit-limit (parse-integer (getf values :credit-limit))
                                              :active (getf values :active) :notes (getf values :notes))))
                       (reply 303 nil "" :location (format nil "/customers/~D/edit?saved=1" id))))))))
        (t (not-found))))))

(defun main ()
  (let ((port (parse-integer (second sb-ext:*posix-argv*))))
    (setf *customers* (load-customers (third sb-ext:*posix-argv*)))
    (serve (lambda () (make-bench-acceptor port)))))

#-bench-image (main)
