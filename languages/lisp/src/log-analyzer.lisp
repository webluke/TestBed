;;;; Task: log-analyzer - web access log statistics (combined log format + response time).
;;;;
;;;; Approach: the log is streamed with READ-LINE. Each line is checked by a HAND-WRITTEN
;;;; left-to-right scanner that implements the spec's regular expression field by field (IP of
;;;; four 1-3 digit groups, " - ", user, "[DD/Mon/YYYY:HH:MM:SS +zzzz]", the quoted request,
;;;; status, bytes, two quoted strings, response time to the end of the line). Every part of
;;;; the expression ends at a fixed delimiter that the part itself cannot contain (a space, a
;;;; quote, a non-digit), so a single forward scan without backtracking accepts exactly the lines
;;;; the regex accepts. Lines that fail are counted as malformed. Counters live in EQUAL hash
;;;; tables (client IPs, hours, URLs); each URL keeps an adjustable fixnum vector of response
;;;; times, sorted at the end for the nearest-rank p95.
;;;;
;;;; Common Lisp notes: neither ANSI CL nor SBCL's contribs have a regular expression engine
;;;; (CL-PPCRE is a third-party library), hence the hand-written parser. The file is ASCII, so it
;;;; is read with the :LATIN-1 external format (one byte = one character, no decoding work).
;;;; STRING< compares character codes, which for ASCII is the spec's byte order. See hello.lisp
;;;; for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defconstant +min-p95-requests+ 20)
(defparameter *months* #("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))

(defstruct (entry (:constructor make-entry (ip dd month yyyy hh url status bytes micros)))
  ip dd (month 0 :type fixnum) yyyy hh url (status 0 :type fixnum) (bytes 0 :type fixnum)
  (micros 0 :type fixnum))

(defun parse-line (s)
  "Scan one log line (without its newline). Returns an ENTRY, or NIL if the line is malformed."
  (declare (type simple-string s))
  (let ((pos 0)
        (len (length s)))
    (declare (type fixnum pos len))
    (labels ((digit-p (i) (and (< i len) (digit-char-p (schar s i))))
             (lit (string)
               ;; match STRING at POS and advance, or fail
               (declare (type simple-string string))
               (let ((end (+ pos (length string))))
                 (when (and (<= end len) (string= string s :start2 pos :end2 end))
                   (setf pos end))))
             (digits (min max)
               ;; a run of MIN..MAX digits at POS; returns its start index. Every digit group in
               ;; the expression is followed by a non-digit, so a longer run can never match.
               (let ((start pos))
                 (loop while (digit-p pos) do (incf pos))
                 (when (<= min (- pos start) max)
                   start)))
             (until (ch)
               ;; one or more characters other than CH (and other than space if CH is a space);
               ;; returns the start index and leaves POS on CH
               (let ((start pos)
                     (end (position ch s :start pos)))
                 (when (and end (> end start))
                   (setf pos end)
                   start)))
             (number-at (start end) (parse-integer s :start start :end end)))
      (let (ip-end user-start dd-start mon-start yyyy-start hh-start target-start target-end
            status-start bytes bytes-start micros-start month)
        (declare (ignorable user-start))
        (unless (and (digits 1 3) (lit ".") (digits 1 3) (lit ".") (digits 1 3) (lit ".") (digits 1 3))
          (return-from parse-line nil))
        (setf ip-end pos)
        (unless (and (lit " - ") (setf user-start (until #\Space)) (lit " [")
                     (setf dd-start (digits 2 2)) (lit "/"))
          (return-from parse-line nil))
        ;; month: [A-Z][a-z]{2}, and one of the twelve names
        (setf mon-start pos)
        (unless (and (<= (+ pos 3) len)
                     (upper-case-p (schar s pos)) (lower-case-p (schar s (+ pos 1)))
                     (lower-case-p (schar s (+ pos 2)))
                     (< (char-code (schar s pos)) 128) (< (char-code (schar s (+ pos 1))) 128)
                     (< (char-code (schar s (+ pos 2))) 128))
          (return-from parse-line nil))
        (incf pos 3)
        (unless (and (lit "/") (setf yyyy-start (digits 4 4)) (lit ":") (setf hh-start (digits 2 2))
                     (lit ":") (digits 2 2) (lit ":") (digits 2 2) (lit " ")
                     (< pos len) (find (schar s pos) "+-") (incf pos) (digits 4 4)
                     (lit "] \""))
          (return-from parse-line nil))
        ;; request: method [A-Z]+, space, target \S+, space, HTTP/d.d
        (let ((start pos))
          (loop while (and (< pos len) (char<= #\A (schar s pos) #\Z)) do (incf pos))
          (unless (and (> pos start) (lit " ")) (return-from parse-line nil)))
        (unless (and (setf target-start (until #\Space)) (setf target-end pos)
                     (lit " HTTP/") (digits 1 1) (lit ".") (digits 1 1) (lit "\" "))
          (return-from parse-line nil))
        ;; status [1-5]\d\d
        (unless (and (setf status-start (digits 3 3))
                     (char<= #\1 (schar s status-start) #\5)
                     (lit " "))
          (return-from parse-line nil))
        ;; bytes: \d+ or -
        (cond ((lit "-") (setf bytes 0))
              ((setf bytes-start (digits 1 most-positive-fixnum))
               (setf bytes (number-at bytes-start pos)))
              (t (return-from parse-line nil)))
        ;; "referer" "user agent": anything but a quote (possibly empty)
        (unless (and (lit " \"") (setf pos (or (position #\" s :start pos) len)) (lit "\" \"")
                     (setf pos (or (position #\" s :start pos) len)) (lit "\" "))
          (return-from parse-line nil))
        ;; response time: digits up to the end of the line
        (setf micros-start (digits 1 most-positive-fixnum))
        (unless (and micros-start (= pos len))
          (return-from parse-line nil))
        (setf month (position (subseq s mon-start (+ mon-start 3)) *months* :test #'string=))
        (unless month (return-from parse-line nil))
        (let ((q (position #\? s :start target-start :end target-end)))
          (make-entry (subseq s 0 ip-end)
                      (subseq s dd-start (+ dd-start 2))
                      (1+ month)
                      (subseq s yyyy-start (+ yyyy-start 4))
                      (subseq s hh-start (+ hh-start 2))
                      (subseq s target-start (or q target-end))
                      (- (char-code (schar s status-start)) 48)
                      bytes
                      (number-at micros-start len)))))))

(defun pct (count total)
  "COUNT/TOTAL as a percentage with two decimals, rounded half-up in integer arithmetic."
  (let ((h (if (zerop total) 0 (floor (+ (* count 20000) total) (* 2 total)))))
    (format nil "~D.~2,'0D" (floor h 100) (mod h 100))))

(defun main ()
  (let ((lines 0) (malformed 0) (total-bytes 0)
        (ips (make-hash-table :test 'equal))
        (status-class (make-array 6 :element-type 'fixnum :initial-element 0))
        (hours (make-hash-table :test 'equal))
        (times (make-hash-table :test 'equal)))     ; url -> adjustable fixnum vector
    (declare (type fixnum lines malformed total-bytes))
    (with-open-file (in (second sb-ext:*posix-argv*) :external-format :latin-1)
      (loop for line = (read-line in nil)
            while line
            do (incf lines)
               (let ((e (parse-line (coerce line 'simple-string))))
                 (if (null e)
                     (incf malformed)
                     (progn
                       (setf (gethash (entry-ip e) ips) t)
                       (incf (aref status-class (entry-status e)))
                       (incf total-bytes (entry-bytes e))
                       (incf (the fixnum (gethash (format nil "~A-~2,'0D-~AT~A" (entry-yyyy e) (entry-month e)
                                                         (entry-dd e) (entry-hh e))
                                                 hours 0)))
                       (vector-push-extend (entry-micros e)
                                           (or (gethash (entry-url e) times)
                                               (setf (gethash (entry-url e) times)
                                                     (make-array 16 :element-type 'fixnum
                                                                    :adjustable t :fill-pointer 0)))))))))
    (let ((requests (- lines malformed))
          (urls (loop for url being the hash-keys of times using (hash-value ts)
                      collect (cons url ts))))
      (format t "lines=~D~%requests=~D~%malformed=~D~%unique_ips=~D~%bytes=~D~%"
              lines requests malformed (hash-table-count ips) total-bytes)
      (loop for c from 1 to 5
            do (format t "status ~Dxx ~D ~A~%" c (aref status-class c) (pct (aref status-class c) requests)))
      (dolist (key (sort (loop for k being the hash-keys of hours collect k) #'string<))
        (format t "hour ~A ~D~%" key (gethash key hours)))
      (let ((by-count (sort (copy-list urls)
                            (lambda (a b)
                              (let ((na (length (cdr a))) (nb (length (cdr b))))
                                (or (> na nb) (and (= na nb) (string< (car a) (car b)))))))))
        (loop for (url . ts) in by-count
              for rank from 1 to 10
              do (format t "top_count ~D ~D ~A~%" rank (length ts) url)))
      (let ((p95 '()))
        (loop for (url . ts) in urls
              for n = (length ts)
              when (>= n +min-p95-requests+)
                do (let ((sorted (sort ts #'<)))           ; nearest rank: ceil(0.95 n)
                     (push (list (aref sorted (1- (floor (+ (* 95 n) 99) 100))) n url) p95)))
        (setf p95 (sort p95 (lambda (a b) (or (> (first a) (first b))
                                              (and (= (first a) (first b)) (string< (third a) (third b)))))))
        (loop for (p n url) in p95
              for rank from 1 to 10
              do (format t "top_p95 ~D ~D ~D ~A~%" rank p n url))))
    (finish-output)))

#-bench-image (main)
