;;;; Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
;;;;
;;;; Approach: SB-BSD-SOCKETS with one SB-THREAD thread per connection (500 at the default size),
;;;; like the Python reference. Each thread receives bytes into a buffer, splits them into lines
;;;; at \n (a trailing \r is dropped) and handles each line. Lines stay octet vectors: a MSG's
;;;; text is copied byte for byte into "<room> <name>: <text>\n", so any UTF-8 passes through
;;;; unchanged. Each room has a mutex that is held while a message is sent to every member, so
;;;; all receivers see one room's messages in one order and each sender's messages in the order
;;;; it sent them; joining (and sending its OK) happens under the same mutex, so a member gets
;;;; exactly the messages processed after its OK. Each client also has a write mutex so a reply
;;;; (ERR, BYE) never interleaves with a broadcast line. Sends to a client that has gone away
;;;; are ignored. SHUTDOWN answers BYE, closes every connection and ends the process.
;;;;
;;;; Common Lisp notes: ANSI CL has no networking or threads; SB-BSD-SOCKETS (a contrib that
;;;; ships with SBCL) and SB-THREAD (part of SBCL) are SBCL's own. SB-EXT:EXIT :ABORT T ends
;;;; the process from the connection thread that received SHUTDOWN. See hello.lisp for the
;;;; script/image dual use of this file.

(require :sb-bsd-sockets)

(declaim (optimize (speed 1) (safety 1)))

(defconstant +max-line+ 4096)

(defstruct client socket (wlock (sb-thread:make-mutex :name "client write")) room name)
(defstruct chat-room (lock (sb-thread:make-mutex :name "room")) (members '()))

(defvar *rooms* (make-hash-table :test 'equal))
(defvar *rooms-lock* (sb-thread:make-mutex :name "rooms"))
(defvar *clients* '())
(defvar *clients-lock* (sb-thread:make-mutex :name "clients"))

(defun octets (string) (sb-ext:string-to-octets string :external-format :utf-8))

(defun find-room (name)
  (sb-thread:with-mutex (*rooms-lock*)
    (or (gethash name *rooms*) (setf (gethash name *rooms*) (make-chat-room)))))

(defun send (client bytes)
  "Send BYTES to CLIENT under its write mutex; errors (the client has gone away) are ignored."
  (sb-thread:with-mutex ((client-wlock client))
    (handler-case
        (let ((sent 0))
          (loop while (< sent (length bytes))
                do (incf sent (sb-bsd-sockets:socket-send (client-socket client) (subseq bytes sent) nil))))
      (error () nil))))

(defun leave (me)
  (when (client-room me)
    (let ((r (find-room (client-room me))))
      (sb-thread:with-mutex ((chat-room-lock r))
        (setf (chat-room-members r) (delete me (chat-room-members r)))))
    (setf (client-room me) nil)))

(defun name-p (s)
  "1-32 characters of A-Z a-z 0-9 _ -."
  (and (<= 1 (length s) 32)
       (every (lambda (c) (or (char<= #\A c #\Z) (char<= #\a c #\z) (char<= #\0 c #\9) (char= c #\_) (char= c #\-)))
              s)))

(defun starts-with (line prefix)
  (and (>= (length line) (length prefix))
       (loop for i below (length prefix) always (= (aref line i) (char-code (char prefix i))))))

(defun command (me line)
  "Handle one line (an octet vector). Returns :CLOSE, :SHUTDOWN or NIL (keep reading)."
  (let ((text (map 'string #'code-char line)))     ; Latin-1 view: only ASCII commands are compared
    (cond
      ((and (starts-with line "MSG ") (client-room me))
       (let ((data (concatenate '(vector (unsigned-byte 8))
                                (octets (format nil "~A ~A: " (client-room me) (client-name me)))
                                (subseq line 4) #(10)))
             (r (find-room (client-room me))))
         (sb-thread:with-mutex ((chat-room-lock r))
           (dolist (other (chat-room-members r))
             (send other data))))
       nil)
      ((and (starts-with line "JOIN ") (null (client-room me)))
       (let* ((sp1 (position #\Space text))
              (sp2 (position #\Space text :start (1+ sp1)))
              (room-name (and sp2 (subseq text (1+ sp1) sp2)))
              (name (and sp2 (subseq text (1+ sp2)))))
         (if (and sp2 (name-p room-name) (name-p name))
             (let ((r (find-room room-name)))
               (setf (client-name me) name)
               (sb-thread:with-mutex ((chat-room-lock r))
                 (setf (client-room me) room-name)
                 (push me (chat-room-members r))
                 (send me (octets (format nil "OK~%")))))
             (send me (octets (format nil "ERR~%")))))
       nil)
      ((string= text "QUIT")
       (leave me)
       (send me (octets (format nil "BYE~%")))
       :close)
      ((string= text "SHUTDOWN")
       (send me (octets (format nil "BYE~%")))
       :shutdown)
      (t (send me (octets (format nil "ERR~%")))
         nil))))

(defun serve (me)
  "Read lines from ME's socket until QUIT, SHUTDOWN or disconnect. Returns :SHUTDOWN or NIL."
  (let ((buf (make-array 8192 :element-type '(unsigned-byte 8)))
        (pending (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop
      (let ((n (handler-case (nth-value 1 (sb-bsd-sockets:socket-receive (client-socket me) buf nil))
                 (error () nil))))
        (when (or (null n) (zerop n)) (return nil))  ; disconnected without QUIT
        (loop for i below n do (vector-push-extend (aref buf i) pending))
        (let ((start 0))
          (loop for nl = (position 10 pending :start start)
                while nl
                do (let* ((end (if (and (> nl start) (= (aref pending (1- nl)) 13)) (1- nl) nl))
                          (result (command me (subseq pending start end))))
                     (setf start (1+ nl))
                     (when result (return-from serve result))))
          ;; keep the unfinished line
          (let ((rest (subseq pending start)))
            (when (> (length rest) (+ +max-line+ 2))
              (return nil))                            ; not the protocol: drop the connection
            (setf (fill-pointer pending) 0)
            (loop for b across rest do (vector-push-extend b pending))))))))

(defun main ()
  (let ((server (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp)))
    (sb-bsd-sockets:socket-bind server #(127 0 0 1) (parse-integer (second sb-ext:*posix-argv*)))
    (sb-bsd-sockets:socket-listen server 512)
    (loop
      (let ((me (make-client :socket (sb-bsd-sockets:socket-accept server))))
        (sb-thread:with-mutex (*clients-lock*) (push me *clients*))
        (sb-thread:make-thread
         (lambda ()
           (let ((result (handler-case (serve me)
                           (error (e) (format *error-output* "chat-server: ~A~%" e) nil))))
             (leave me)
             (sb-thread:with-mutex (*clients-lock*) (setf *clients* (delete me *clients*)))
             (when (eq result :shutdown)
               (sb-thread:with-mutex (*clients-lock*)
                 (dolist (c (cons me *clients*))
                   (ignore-errors (sb-bsd-sockets:socket-close (client-socket c)))))
               (sb-ext:exit :code 0 :abort t))
             (ignore-errors (sb-bsd-sockets:socket-close (client-socket me)))))
         :name "connection")))))

#-bench-image (main)
