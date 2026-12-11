;;;; Task: http - minimal HTTP server.
;;;;
;;;; Third-party variant "web-hunchentoot": Hunchentoot 1.3.1 (Quicklisp 2026-11-29, built with
;;;; the :HUNCHENTOOT-NO-SSL feature, so no OpenSSL) instead of the stdlib row's hand-written
;;;; server on SB-BSD-SOCKETS. Hunchentoot's default taskmaster serves each connection in its own
;;;; thread and does the HTTP parsing, Content-Length and connection handling; an ACCEPTOR
;;;; subclass routes in ACCEPTOR-DISPATCH-REQUEST on the raw request target (Hunchentoot's
;;;; SCRIPT-NAME is URL-decoded), so only the exact paths of the spec match. Bodies are returned
;;;; as UTF-8 octets, which keeps Hunchentoot from adding "; charset=" to text/plain.
;;;; /shutdown signals a semaphore; the main thread then stops the acceptor softly (it waits until
;;;; the "bye" response has been written) and exits with code 0.
;;;;
;;;; Built into an executable image like the sbcl-image row: languages/lisp/third-party/env.lisp
;;;; loads the project-local Quicklisp first, so the QUICKLOAD below only loads compiled files.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :hunchentoot :silent t))

(declaim (optimize (speed 1) (safety 1)))

(defun json-body (n)
  "{\"n\":N,\"sum\":S,\"items\":[{\"id\":0,\"sq\":0},...]} for ids 0..N-1."
  (with-output-to-string (s)
    (format s "{\"n\":~D,\"sum\":~D,\"items\":[" n (loop for i below n sum (* i i)))
    (dotimes (i n)
      (format s "~:[~;,~]{\"id\":~D,\"sq\":~D}" (plusp i) i (* i i)))
    (write-string "]}" s)))

(defun query-n (query)
  "Value of the n=K parameter in QUERY (an a=b&c=d string), or 0."
  (loop for start = 0 then (1+ amp)
        for amp = (position #\& query :start start)
        for param = (subseq query start amp)
        when (and (> (length param) 2) (string= param "n=" :end1 2))
          do (return (or (parse-integer param :start 2 :junk-allowed t) 0))
        while amp
        finally (return 0)))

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

(defmethod hunchentoot:acceptor-dispatch-request ((acceptor bench-acceptor) request)
  (let* ((target (hunchentoot:request-uri request))
         (qpos (position #\? target))
         (path (subseq target 0 qpos))
         (query (if qpos (subseq target (1+ qpos)) "")))
    (cond ((string= path "/") (reply 200 "text/plain" "Hello, World!"))
          ((string= path "/json") (reply 200 "application/json" (json-body (query-n query))))
          ((string= path "/shutdown")
           (sb-thread:signal-semaphore *stop*)
           (reply 200 "text/plain" "bye"))
          (t (reply 404 "text/plain" "Not Found")))))

(defun main ()
  (let ((port (parse-integer (second sb-ext:*posix-argv*))))
    (serve (lambda () (make-bench-acceptor port)))))

#-bench-image (main)
