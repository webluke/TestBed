;;;; Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
;;;; urlencoded posts, 303 after a save, 422 with errors).
;;;;
;;;; Approach: a hand-written HTTP/1.1 server on SB-BSD-SOCKETS. The main thread accepts
;;;; connections on 127.0.0.1:<port> and starts one SB-THREAD thread per connection; the thread
;;;; reads the request head up to the blank line, then Content-Length bytes of body, routes it,
;;;; answers with Content-Length and "Connection: close", and closes the socket. The customers
;;;; file is parsed at start-up by a small hand-written JSON parser into CUSTOMER structs in a
;;;; vector indexed by id; one mutex guards it, and a save replaces the whole struct, so a reader
;;;; sees either the old or the new record. Pages are built with WITH-OUTPUT-TO-STRING; every
;;;; text from the data goes through HTML-ESCAPE. Form bodies and query strings are decoded as
;;;; browsers encode them ("+" -> space, %XX -> byte, then UTF-8); the last value of a repeated
;;;; key wins. /shutdown answers "bye", closes the connection and ends the process (code 0).
;;;;
;;;; Common Lisp notes: ANSI CL has no networking, no HTTP server and no JSON; SB-BSD-SOCKETS is
;;;; a contrib module that ships with every SBCL (see http.lisp) and SB-THREAD is part of SBCL,
;;;; so this is the "language with only sockets" path of the spec. A Lisp character is a Unicode
;;;; code point, so LENGTH of a decoded name counts code points as the validation rule requires.
;;;; See hello.lisp for the script/image dual use of this file.

(require :sb-bsd-sockets)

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

(defun url-decode (s start end)
  "Browser form decoding of S[START, END): + -> space, %XX -> byte, then the bytes as UTF-8."
  (let ((bytes (make-array (- end start) :element-type '(unsigned-byte 8) :fill-pointer 0)))
    (loop with i = start
          while (< i end)
          do (let ((ch (char s i)))
               (cond ((char= ch #\+) (vector-push 32 bytes) (incf i))
                     ((and (char= ch #\%) (<= (+ i 3) end)
                           (digit-char-p (char s (+ i 1)) 16) (digit-char-p (char s (+ i 2)) 16))
                      (vector-push (parse-integer s :start (1+ i) :end (+ i 3) :radix 16) bytes)
                      (incf i 3))
                     (t (vector-push (logand (char-code ch) #xFF) bytes) (incf i)))))
    (sb-ext:octets-to-string (coerce bytes '(simple-array (unsigned-byte 8) (*)))
                             :external-format (list :utf-8 :replacement (code-char #xFFFD)))))

(defun parse-pairs (s)
  "An EQUAL hash table of the decoded key=value pairs of S; a repeated key keeps its last value."
  (let ((table (make-hash-table :test 'equal)))
    (loop for start = 0 then (1+ amp)
          for amp = (position #\& s :start start)
          for end = (or amp (length s))
          do (when (> end start)
               (let ((eq-pos (position #\= s :start start :end end)))
                 (setf (gethash (url-decode s start (or eq-pos end)) table)
                       (if eq-pos (url-decode s (1+ eq-pos) end) ""))))
          while amp)
    table))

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

;;; ---- HTTP ----

(defun utf8 (s) (sb-ext:string-to-octets s :external-format :utf-8))

(defun read-request (socket)
  "Read one request. Returns (values method target body-octets), or NIL if the peer closed early."
  (let ((buf (make-array 8192 :element-type '(unsigned-byte 8)))
        (data (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0))
        head-end)
    (flet ((receive ()
             (let ((n (nth-value 1 (sb-bsd-sockets:socket-receive socket buf nil))))
               (when (or (null n) (zerop n)) (return-from read-request nil))
               (loop for i below n do (vector-push-extend (aref buf i) data)))))
      (loop until (setf head-end (search #(13 10 13 10) data)) do (receive))
      (let* ((head (map 'string #'code-char (subseq data 0 head-end)))
             (eol (or (search (coerce '(#\Return #\Newline) 'string) head) (length head)))
             (line (subseq head 0 eol))
             (sp1 (position #\Space line))
             (sp2 (and sp1 (position #\Space line :start (1+ sp1))))
             (length (loop for start = (+ eol 2) then (+ end 2)
                           while (< start (length head))
                           for end = (or (search (coerce '(#\Return #\Newline) 'string) head :start2 start)
                                         (length head))
                           do (let* ((h (subseq head start end)) (colon (position #\: h)))
                                (when (and colon (string-equal (subseq h 0 colon) "content-length"))
                                  (return (parse-integer h :start (1+ colon)))))
                           finally (return 0)))
             (body-start (+ head-end 4)))
        (loop while (< (- (length data) body-start) length) do (receive))
        (values (subseq line 0 sp1)
                (if sp1 (subseq line (1+ sp1) sp2) "")
                (subseq data body-start (+ body-start length)))))))

(defun send-all (socket bytes)
  (let ((sent 0))
    (loop while (< sent (length bytes))
          do (incf sent (sb-bsd-sockets:socket-send socket (subseq bytes sent) nil)))))

(defun respond (socket status content-type body &key location)
  (let ((octets (if (stringp body) (utf8 body) body))
        (crlf (coerce '(#\Return #\Newline) 'string)))
    (send-all socket
              (concatenate '(vector (unsigned-byte 8))
                           (utf8 (with-output-to-string (h)
                                   (format h "HTTP/1.1 ~D ~A~A" status
                                           (case status (200 "OK") (303 "See Other") (422 "Unprocessable Content")
                                             (t "Not Found"))
                                           crlf)
                                   (when content-type (format h "Content-Type: ~A~A" content-type crlf))
                                   (when location (format h "Location: ~A~A" location crlf))
                                   (format h "Content-Length: ~D~AConnection: close~A~A" (length octets) crlf crlf crlf)))
                           octets))))

(defun customer-by-id-text (text)
  "The customer id for a path segment of ASCII digits naming an existing customer, else NIL."
  (when (all-digits-p text)
    (let ((id (parse-integer text)))
      (and (<= 1 id (length *customers*)) id))))

(defun handle (socket)
  "Serve one request. Returns true when the server is to shut down."
  (multiple-value-bind (method target body) (read-request socket)
    (unless method (return-from handle nil))
    (let* ((q (position #\? target))
           (path (subseq target 0 q))
           (query (if q (subseq target (1+ q)) ""))
           (segs (loop for start = 0 then (1+ slash)
                       for slash = (position #\/ path :start start)
                       collect (subseq path start slash)
                       while slash)))
      (flet ((not-found () (respond socket 404 "text/plain" "Not Found") nil)
             (html (status text) (respond socket status "text/html; charset=utf-8" text) nil))
        (cond
          ((string= method "GET")
           (cond
             ((string= path "/")
              (let* ((pages (ceiling (length *customers*) +page-size+))
                     (p (gethash "page" (parse-pairs query) "1")))
                (if (and (all-digits-p p) (<= 1 (parse-integer p) pages))
                    (html 200 (list-page (parse-integer p) pages))
                    (not-found))))
             ((string= path "/shutdown")
              (respond socket 200 "text/plain" "bye")
              t)
             ((and (= (length segs) 4) (string= (second segs) "customers") (string= (fourth segs) "edit"))
              (let ((id (customer-by-id-text (third segs))))
                (if id
                    (html 200 (edit-page id (record-values (sb-thread:with-mutex (*lock*) (aref *customers* (1- id))))
                                         :saved (equal (gethash "saved" (parse-pairs query)) "1")))
                    (not-found))))
             (t (not-found))))
          ((and (string= method "POST") (= (length segs) 3) (string= (second segs) "customers") (null q))
           (let ((id (customer-by-id-text (third segs))))
             (if (null id)
                 (not-found)
                 (let* ((form (parse-pairs (map 'string #'code-char body)))
                        (values (list :name (gethash "name" form "") :email (gethash "email" form "")
                                      :phone (gethash "phone" form "") :credit-limit (gethash "credit_limit" form "")
                                      :active (nth-value 1 (gethash "active" form)) :notes (gethash "notes" form "")))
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
                         (respond socket 303 nil "" :location (format nil "/customers/~D/edit?saved=1" id))
                         nil))))))
          (t (not-found)))))))                        ; any other method (its body was read)

(defun main ()
  (let ((port (parse-integer (second sb-ext:*posix-argv*)))
        (server (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp)))
    (setf *customers* (load-customers (third sb-ext:*posix-argv*)))
    (sb-bsd-sockets:socket-bind server #(127 0 0 1) port)
    (sb-bsd-sockets:socket-listen server 128)
    (loop
      (let ((client (sb-bsd-sockets:socket-accept server)))
        (sb-thread:make-thread
         (lambda ()
           (let ((stop (handler-case (unwind-protect (handle client)
                                       (sb-bsd-sockets:socket-close client))
                         (error (e) (format *error-output* "biz-web: ~A~%" e) nil))))
             (when stop
               (finish-output)
               (sb-ext:exit :code 0 :abort t))))     ; /shutdown: end the process now
         :name "connection")))))

#-bench-image (main)
