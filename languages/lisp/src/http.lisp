;;;; Task: http - minimal HTTP/1.1 server on raw TCP sockets.
;;;;
;;;; Approach: one thread accepts connections on 127.0.0.1:<port> and serves them one at a
;;;; time: read until the blank line that ends the request headers, route on the request
;;;; target, send a response with Content-Length and "Connection: close", close the socket.
;;;; /shutdown answers "bye" and leaves the accept loop so the process exits with code 0.
;;;;
;;;; Common Lisp notes: ANSI Common Lisp has no networking and no HTTP server. SB-BSD-SOCKETS
;;;; is a contrib module that ships with every SBCL (loaded with REQUIRE, no download), so it
;;;; counts as the implementation's standard library here - but it is SBCL-specific, not
;;;; portable CL. The image variant loads it at build time and saves it into the executable.
;;;; See hello.lisp for the script/image dual use of this file.

(require :sb-bsd-sockets)

(declaim (optimize (speed 1) (safety 1)))

(defun octets (string)
  (sb-ext:string-to-octets string :external-format :latin-1))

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

(defun route (target)
  "Return (values status content-type body shutdown-p) for a request target."
  (let* ((qpos (position #\? target))
         (path (subseq target 0 qpos))
         (query (if qpos (subseq target (1+ qpos)) "")))
    (cond ((string= path "/") (values 200 "text/plain" "Hello, World!" nil))
          ((string= path "/json") (values 200 "application/json" (json-body (query-n query)) nil))
          ((string= path "/shutdown") (values 200 "text/plain" "bye" t))
          (t (values 404 "text/plain" "Not Found" nil)))))

(defun read-request-line (socket)
  "Receive until the end of the request headers; return the first line as a string."
  (let ((buffer (make-array 4096 :element-type '(unsigned-byte 8)))
        (request (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop
      (let ((n (nth-value 1 (sb-bsd-sockets:socket-receive socket buffer nil))))
        (when (or (null n) (zerop n)) (return))
        (loop for i below n do (vector-push-extend (aref buffer i) request))
        (when (search #(13 10 13 10) request) (return))))
    (let ((eol (or (search #(13 10) request) (length request))))
      (map 'string #'code-char (subseq request 0 eol)))))

(defun send-all (socket bytes)
  (let ((sent 0))
    (loop while (< sent (length bytes))
          do (incf sent (sb-bsd-sockets:socket-send socket (subseq bytes sent) nil)))))

(defun handle (client)
  "Serve one request on CLIENT; return true when the server should stop."
  (let* ((line (read-request-line client))
         (sp1 (position #\Space line))
         (sp2 (and sp1 (position #\Space line :start (1+ sp1))))
         (target (if sp1 (subseq line (1+ sp1) sp2) "")))
    (multiple-value-bind (status ctype body stop) (route target)
      (let ((body-octets (octets body)))
        (send-all client
                  (concatenate '(vector (unsigned-byte 8))
                               (octets (format nil "HTTP/1.1 ~D ~A~C~CContent-Type: ~A~C~CContent-Length: ~D~C~CConnection: close~C~C~C~C"
                                               status (if (= status 200) "OK" "Not Found")
                                               #\Return #\Newline ctype #\Return #\Newline
                                               (length body-octets) #\Return #\Newline
                                               #\Return #\Newline #\Return #\Newline))
                               body-octets))
        stop))))

(defun main ()
  (let ((port (parse-integer (second sb-ext:*posix-argv*)))
        (server (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp)))
    (sb-bsd-sockets:socket-bind server #(127 0 0 1) port)
    (sb-bsd-sockets:socket-listen server 128)
    (unwind-protect
         (loop
           (let* ((client (sb-bsd-sockets:socket-accept server))
                  (stop (unwind-protect (handle client)
                          (sb-bsd-sockets:socket-close client))))
             (when stop (return))))
      (sb-bsd-sockets:socket-close server))
    (finish-output)))

#-bench-image (main)
