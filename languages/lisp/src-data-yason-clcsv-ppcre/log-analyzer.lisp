;;;; Task: log-analyzer - web access log statistics (combined log format + response time).
;;;;
;;;; Third-party variant "data-yason-clcsv-ppcre": every line is matched by CL-PPCRE 2.1.2
;;;; (Quicklisp 2026-11-29) against the spec's regular expression, compiled once with
;;;; CREATE-SCANNER and anchored with ^ ... \z, instead of the stdlib row's hand-written scanner.
;;;; SCAN returns the start and end of every group, so the fields are cut out with SUBSEQ. Lines
;;;; that don't match, or whose month is not one of the twelve names, are malformed. The rest is
;;;; the stdlib row's code: the log is streamed with READ-LINE (ASCII, read as :LATIN-1), counters
;;;; live in EQUAL hash tables, each URL keeps an adjustable fixnum vector of response times,
;;;; sorted at the end for the nearest-rank p95. Built into an image after env.lisp has loaded
;;;; the project-local Quicklisp (see json.lisp).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :cl-ppcre :silent t))

(declaim (optimize (speed 3) (safety 1)))

(defconstant +min-p95-requests+ 20)
(defparameter *months* #("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))

(defstruct (entry (:constructor make-entry (ip dd month yyyy hh url status bytes micros)))
  ip dd (month 0 :type fixnum) yyyy hh url (status 0 :type fixnum) (bytes 0 :type fixnum)
  (micros 0 :type fixnum))

(defparameter *line-scanner*
  (cl-ppcre:create-scanner
   (concatenate 'string
                "^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] "
                "\"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)\" ([1-5]\\d\\d) (\\d+|-) \"([^\"]*)\" \"([^\"]*)\" (\\d+)\\z")))

(defun parse-line (s)
  "Match one log line (without its newline) against the spec's expression. Returns an ENTRY, or
NIL if the line is malformed."
  (declare (type simple-string s))
  (multiple-value-bind (start end rs re) (cl-ppcre:scan *line-scanner* s)
    (declare (ignore end))
    (when start
      (flet ((group (k) (subseq s (aref rs k) (aref re k)))
             (int (k) (parse-integer s :start (aref rs k) :end (aref re k))))
        (let ((month (position (group 3) *months* :test #'string=)))
          (when month
            (let* ((target (group 10))
                   (q (position #\? target)))
              (make-entry (group 0) (group 2) (1+ month) (group 4) (group 5)
                          (if q (subseq target 0 q) target)
                          (- (char-code (schar s (aref rs 12))) 48)
                          (if (char= (schar s (aref rs 13)) #\-) 0 (int 13))
                          (int 16)))))))))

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
