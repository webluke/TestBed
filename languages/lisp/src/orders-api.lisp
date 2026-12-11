;;;; Task: orders-api - JSON REST service for orders with a status workflow and an append-only
;;;; journal that is replayed on start-up.
;;;;
;;;; Approach: a hand-written HTTP/1.1 server on SB-BSD-SOCKETS, one SB-THREAD thread per
;;;; connection (as in biz-web.lisp): read the head up to the blank line and Content-Length bytes
;;;; of body, route, answer with Content-Length and "Connection: close". Request bodies are parsed
;;;; by a strict hand-written RFC 8259 parser: objects become (:OBJECT . alist), arrays
;;;; (:ARRAY . list), and a number is a Lisp INTEGER only when its text has no fraction and no
;;;; exponent (so 2.0 and 2e0 are not integers); other numbers are (:NUMBER . text). One mutex
;;;; guards the orders, the id counter and the journal: a change takes the lock, applies the
;;;; change, writes its journal line and FINISH-OUTPUT (the bytes reach the OS; no fsync), then
;;;; releases the lock and answers. So ids are dense and the journal order is the change order.
;;;; On start-up the journal is replayed line by line (a last line without a newline is ignored)
;;;; with the same parser. Responses are serialised by hand in the spec's field order.
;;;;
;;;; Common Lisp notes: ANSI CL has no networking and no JSON; SB-BSD-SOCKETS is a contrib that
;;;; ships with SBCL and SB-THREAD is part of SBCL. /shutdown answers "bye" and ends the process
;;;; with SB-EXT:EXIT :ABORT T from the connection thread (every journal line was already
;;;; flushed). See hello.lisp for the script/image dual use of this file.

(require :sb-bsd-sockets)

(declaim (optimize (speed 1) (safety 1)))

(defstruct order id customer-id status lines total-qty)  ; LINES: list of (sku . qty)

(defvar *customer-ids* (make-hash-table))
(defvar *orders* (make-hash-table))                       ; id -> ORDER
(defvar *by-customer* (make-hash-table))                  ; customer id -> order ids, newest first
(defvar *next-id* 1)
(defvar *journal* nil)
(defvar *lock* (sb-thread:make-mutex :name "orders"))

(defparameter *statuses* '("new" "paid" "shipped" "cancelled"))
(defparameter *transitions* '(("new" . "paid") ("paid" . "shipped") ("new" . "cancelled")))

;;; ---- JSON ----

(define-condition json-error (error) ())

(defun parse-json (text)
  "Strict RFC 8259 parser. Signals JSON-ERROR on invalid input."
  (let ((pos 0) (len (length text)))
    (labels ((fail () (error 'json-error))
             (peek () (if (< pos len) (char text pos) (code-char 0)))
             (skip-ws () (loop while (and (< pos len) (member (char text pos) '(#\Space #\Newline #\Return #\Tab)))
                               do (incf pos)))
             (expect (ch) (unless (char= (peek) ch) (fail)) (incf pos))
             (value ()
               (skip-ws)
               (let ((ch (peek)))
                 (cond ((char= ch #\{) (incf pos)
                        (cons :object (members #\} (lambda ()
                                                     (skip-ws) (expect #\")
                                                     (let ((k (str))) (skip-ws) (expect #\:) (cons k (value)))))))
                       ((char= ch #\[) (incf pos) (cons :array (members #\] #'value)))
                       ((char= ch #\") (incf pos) (str))
                       ((char= ch #\t) (word "true" :true))
                       ((char= ch #\f) (word "false" :false))
                       ((char= ch #\n) (word "null" :null))
                       ((or (char= ch #\-) (digit-char-p ch)) (num))
                       (t (fail)))))
             (members (close item)
               (skip-ws)
               (if (char= (peek) close)
                   (progn (incf pos) '())
                   (loop collect (funcall item)
                         do (skip-ws)
                            (cond ((char= (peek) #\,) (incf pos))
                                  ((char= (peek) close) (incf pos) (loop-finish))
                                  (t (fail))))))
             (word (w result)
               (unless (and (<= (+ pos (length w)) len) (string= w text :start2 pos :end2 (+ pos (length w))))
                 (fail))
               (incf pos (length w))
               result)
             (digits ()
               (let ((start pos))
                 (loop while (and (< pos len) (char<= #\0 (char text pos) #\9)) do (incf pos))
                 (when (= pos start) (fail))))
             (num ()
               ;; -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
               (let ((start pos) (integer t))
                 (when (char= (peek) #\-) (incf pos))
                 (if (char= (peek) #\0) (incf pos) (digits))
                 (when (char= (peek) #\.) (incf pos) (digits) (setf integer nil))
                 (when (char-equal (peek) #\e)
                   (incf pos)
                   (when (find (peek) "+-") (incf pos))
                   (digits)
                   (setf integer nil))
                 (if integer
                     (parse-integer text :start start :end pos)
                     (cons :number (subseq text start pos)))))
             (hex4 ()
               (unless (and (<= (+ pos 4) len) (every (lambda (c) (digit-char-p c 16)) (subseq text pos (+ pos 4))))
                 (fail))
               (prog1 (parse-integer text :start pos :end (+ pos 4) :radix 16) (incf pos 4)))
             (str ()
               (with-output-to-string (out)
                 (loop
                   (when (>= pos len) (fail))
                   (let ((ch (char text pos)))
                     (incf pos)
                     (cond ((char= ch #\") (return))
                           ((< (char-code ch) 32) (fail))
                           ((char/= ch #\\) (write-char ch out))
                           (t (let ((esc (peek)))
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
                                           (let ((save pos))
                                             (incf pos 2)
                                             (let ((low (hex4)))
                                               (if (<= #xDC00 low #xDFFF)
                                                   (setf code (+ #x10000 (ash (- code #xD800) 10) (- low #xDC00)))
                                                   (setf pos save)))))
                                         (write-char (code-char code) out)))
                                  (t (fail)))))))))))
      (prog1 (value)
        (skip-ws)
        (unless (= pos len) (fail))))))

(defun json-object-p (v) (and (consp v) (eq (car v) :object)))
(defun json-array-p (v) (and (consp v) (eq (car v) :array)))
(defun get-field (object key)
  "The value of KEY in a parsed object (the last one if repeated), and whether it is present."
  (let ((cell (find key (cdr object) :key #'car :test #'string= :from-end t)))
    (values (cdr cell) (and cell t))))

(defun order-json (o)
  (format nil "{\"id\":~D,\"customer_id\":~D,\"status\":\"~A\",\"lines\":[~{~A~^,~}],\"total_qty\":~D}"
          (order-id o) (order-customer-id o) (order-status o)
          (loop for (sku . qty) in (order-lines o) collect (format nil "{\"sku\":\"~A\",\"qty\":~D}" sku qty))
          (order-total-qty o)))

;;; ---- state ----

(defun apply-create (o)
  (setf (gethash (order-id o) *orders*) o)
  (push (order-id o) (gethash (order-customer-id o) *by-customer*))
  (setf *next-id* (max *next-id* (1+ (order-id o)))))

(defun write-journal (line)
  (write-string line *journal*)
  (write-char #\Newline *journal*)
  (finish-output *journal*))                          ; reaches the OS; no fsync

(defun replay (path)
  (when (probe-file path)
    (with-open-file (in path :external-format :utf-8)
      (loop
        (multiple-value-bind (line missing-newline) (read-line in nil)
          (when (or (null line) missing-newline) (return))  ; a last line without \n is ignored
          (let ((entry (parse-json line)))
            (if (string= (get-field entry "op") "create")
                (let ((o (get-field entry "order")))
                  (apply-create (make-order :id (get-field o "id") :customer-id (get-field o "customer_id")
                                            :status (get-field o "status")
                                            :lines (loop for l in (cdr (get-field o "lines"))
                                                         collect (cons (get-field l "sku") (get-field l "qty")))
                                            :total-qty (get-field o "total_qty"))))
                (setf (order-status (gethash (get-field entry "id") *orders*)) (get-field entry "status")))))))))

;;; ---- request checks ----

(defun sku-p (s)
  "^[A-Z]{3}-[0-9]{4}$, ASCII only."
  (and (stringp s) (= (length s) 8)
       (loop for i below 3 always (char<= #\A (char s i) #\Z))
       (char= (char s 3) #\-)
       (loop for i from 4 below 8 always (char<= #\0 (char s i) #\9))))

(defun check-order (body)
  "Returns (values status error-code) for a rejected request, or (values customer-id lines)."
  (let ((req (handler-case (parse-json (sb-ext:octets-to-string body :external-format :utf-8))
               (error () (return-from check-order (values 400 "bad_request"))))))
    (multiple-value-bind (cid) (get-field (if (json-object-p req) req '(:object)) "customer_id")
      (let ((lines (and (json-object-p req) (get-field req "lines"))))
        (unless (and (json-object-p req) (integerp cid) (json-array-p lines)
                     (every (lambda (l) (and (json-object-p l) (stringp (get-field l "sku")) (integerp (get-field l "qty"))))
                            (cdr lines)))
          (return-from check-order (values 400 "bad_request")))
        (let ((lines (cdr lines)))
          (cond ((not (gethash cid *customer-ids*)) (values 422 "unknown_customer"))
                ((not (<= 1 (length lines) 50)) (values 422 "invalid_lines"))
                (t (dolist (l lines (values cid (mapcar (lambda (l) (cons (get-field l "sku") (get-field l "qty"))) lines)))
                     (unless (sku-p (get-field l "sku")) (return (values 422 "invalid_sku")))
                     (unless (<= 1 (get-field l "qty") 999) (return (values 422 "invalid_qty")))))))))))

;;; ---- HTTP ----

(defun utf8 (s) (sb-ext:string-to-octets s :external-format :utf-8))
(defun crlf () (coerce '(#\Return #\Newline) 'string))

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
             (eol (or (search (crlf) head) (length head)))
             (line (subseq head 0 eol))
             (sp1 (position #\Space line))
             (sp2 (and sp1 (position #\Space line :start (1+ sp1))))
             (length (loop for start = (+ eol 2) then (+ end 2)
                           while (< start (length head))
                           for end = (or (search (crlf) head :start2 start) (length head))
                           do (let* ((h (subseq head start end)) (colon (position #\: h)))
                                (when (and colon (string-equal (subseq h 0 colon) "content-length"))
                                  (return (parse-integer h :start (1+ colon)))))
                           finally (return 0)))
             (body-start (+ head-end 4)))
        (loop while (< (- (length data) body-start) length) do (receive))
        (values (subseq line 0 sp1)
                (if sp1 (subseq line (1+ sp1) sp2) "")
                (coerce (subseq data body-start (+ body-start length)) '(simple-array (unsigned-byte 8) (*))))))))

(defun send-all (socket bytes)
  (let ((sent 0))
    (loop while (< sent (length bytes))
          do (incf sent (sb-bsd-sockets:socket-send socket (subseq bytes sent) nil)))))

(defun respond (socket status content-type body &key location)
  (let ((octets (utf8 body)))
    (send-all socket
              (concatenate '(vector (unsigned-byte 8))
                           (utf8 (with-output-to-string (h)
                                   (format h "HTTP/1.1 ~D ~A~A" status
                                           (case status (200 "OK") (201 "Created") (400 "Bad Request")
                                             (409 "Conflict") (422 "Unprocessable Content") (t "Not Found"))
                                           (crlf))
                                   (format h "Content-Type: ~A~A" content-type (crlf))
                                   (when location (format h "Location: ~A~A" location (crlf)))
                                   (format h "Content-Length: ~D~AConnection: close~A~A" (length octets) (crlf) (crlf) (crlf))))
                           octets))))

(defun all-digits-p (s)
  (and (plusp (length s)) (every (lambda (c) (char<= #\0 c #\9)) s)))

(defun query-value (query key default)
  "The last value of KEY in an a=b&c=d query string (no decoding needed for the digits checked here)."
  (let ((result default))
    (loop for start = 0 then (1+ amp)
          for amp = (position #\& query :start start)
          for pair = (subseq query start amp)
          for eq-pos = (position #\= pair)
          do (when (string= (subseq pair 0 (or eq-pos (length pair))) key)
               (setf result (if eq-pos (subseq pair (1+ eq-pos)) "")))
          while amp)
    result))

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
      (labels ((json (status text &optional location)
                 (respond socket status "application/json" text :location location)
                 nil)
               (err (status code) (json status (format nil "{\"error\":\"~A\"}" code)))
               (path-id (i) (let ((s (nth i segs))) (and s (all-digits-p s) (parse-integer s)))))
        (cond
          ((string= method "GET")
           (cond
             ((string= path "/shutdown")
              (respond socket 200 "text/plain" "bye")
              t)
             ((and (= (length segs) 3) (string= (second segs) "orders"))
              (let ((text (sb-thread:with-mutex (*lock*)
                            (let ((o (and (path-id 2) (gethash (path-id 2) *orders*))))
                              (and o (order-json o))))))
                (if text (json 200 text) (err 404 "not_found"))))
             ((and (= (length segs) 4) (string= (second segs) "customers") (string= (fourth segs) "orders"))
              (let ((cid (path-id 2))
                    (limit (query-value query "limit" "10")))
                (cond ((not (and cid (gethash cid *customer-ids*))) (err 404 "not_found"))
                      ((not (and (all-digits-p limit) (<= 1 (parse-integer limit) 100))) (err 400 "bad_request"))
                      (t (json 200 (sb-thread:with-mutex (*lock*)
                                     (format nil "{\"customer_id\":~D,\"orders\":[~{~A~^,~}]}" cid
                                             (loop for id in (gethash cid *by-customer*)
                                                   repeat (parse-integer limit)
                                                   collect (order-json (gethash id *orders*))))))))))
             (t (err 404 "not_found"))))
          ((and (string= method "POST") (string= target "/orders"))
           (multiple-value-bind (a b) (check-order body)
             (if (stringp b)
                 (err a b)
                 (let ((text (sb-thread:with-mutex (*lock*)
                               (let ((o (make-order :id *next-id* :customer-id a :status "new" :lines b
                                                    :total-qty (reduce #'+ b :key #'cdr))))
                                 (apply-create o)
                                 (write-journal (format nil "{\"op\":\"create\",\"order\":~A}" (order-json o)))
                                 (cons (order-id o) (order-json o))))))
                   (json 201 (cdr text) (format nil "/orders/~D" (car text)))))))
          ((and (string= method "PATCH") (= (length segs) 3) (string= (second segs) "orders") (null q))
           (let* ((id (path-id 2))
                  (exists (and id (sb-thread:with-mutex (*lock*) (gethash id *orders*)))))
             (if (not exists)
                 (err 404 "not_found")
                 (let* ((req (handler-case (parse-json (sb-ext:octets-to-string body :external-format :utf-8))
                               (error () nil)))
                        (status (and (json-object-p req) (get-field req "status"))))
                   (if (not (and (stringp status) (member status *statuses* :test #'string=)))
                       (err 400 "bad_request")
                       (let ((text (sb-thread:with-mutex (*lock*)
                                     (let ((o (gethash id *orders*)))
                                       (when (member (cons (order-status o) status) *transitions* :test #'equal)
                                         (setf (order-status o) status)
                                         (write-journal (format nil "{\"op\":\"status\",\"id\":~D,\"status\":\"~A\"}" id status))
                                         (order-json o))))))
                         (if text (json 200 text) (err 409 "invalid_transition"))))))))
          (t (err 404 "not_found")))))))             ; any other method or path (body already read)

(defun read-customer-ids (path)
  "The customer ids of the customers file: the JSON is parsed in full, only the ids are kept."
  (let* ((text (with-open-file (in path :external-format :utf-8)
                 (let* ((s (make-string (file-length in))) (n (read-sequence s in))) (subseq s 0 n))))
         (doc (parse-json text)))
    (dolist (c (cdr (get-field doc "customers")))
      (setf (gethash (get-field c "id") *customer-ids*) t))))

(defun main ()
  (destructuring-bind (port-text customers-path journal-path) (subseq (rest sb-ext:*posix-argv*) 0 3)
    (read-customer-ids customers-path)
    (replay journal-path)
    (setf *journal* (open journal-path :direction :output :if-exists :append :if-does-not-exist :create
                                       :external-format :utf-8))
    (let ((server (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp)))
      (sb-bsd-sockets:socket-bind server #(127 0 0 1) (parse-integer port-text))
      (sb-bsd-sockets:socket-listen server 128)
      (loop
        (let ((client (sb-bsd-sockets:socket-accept server)))
          (sb-thread:make-thread
           (lambda ()
             (let ((stop (handler-case (unwind-protect (handle client)
                                         (sb-bsd-sockets:socket-close client))
                           (error (e) (format *error-output* "orders-api: ~A~%" e) nil))))
               (when stop
                 (finish-output *journal*)
                 (sb-ext:exit :code 0 :abort t))))   ; /shutdown: end the process now
           :name "connection"))))))

#-bench-image (main)
