;;;; Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
;;;;
;;;; Third-party variant "data-yason-clcsv-ppcre": cl-csv (Quicklisp 2026-11-29) reads the
;;;; records instead of the stdlib row's hand-written RFC 4180 parser. CL-CSV:READ-CSV-ROW is
;;;; called on the UTF-8 file stream one record at a time (it signals END-OF-FILE at the end) (quoted fields with commas, line breaks
;;;; and doubled quotes; CRLF record ends). Money is integer cents throughout. Totals are kept in
;;;; EQUAL hash tables; categories are sorted with STRING<, which compares code points and
;;;; therefore matches UTF-8 byte order. Built into an image after env.lisp has loaded the
;;;; project-local Quicklisp (see json.lisp).

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :cl-csv :silent t))

(defun cents (price)
  "\"12.34\" -> 1234"
  (let ((dot (position #\. price)))
    (+ (* 100 (parse-integer price :end dot)) (parse-integer price :start (1+ dot)))))

(defun money (cents)
  (multiple-value-bind (dollars rest) (floor cents 100)
    (format nil "~D.~2,'0D" dollars rest)))

(defun main ()
  (with-open-file (in (second sb-ext:*posix-argv*) :external-format :utf-8)
  (let* ((next-record (lambda () (handler-case (cl-csv:read-csv-row in) (end-of-file () nil))))
         (header (funcall next-record))
         (ci (position "category" header :test #'string=))
         (qi (position "quantity" header :test #'string=))
         (pri (position "unit_price" header :test #'string=))
         (ui (position "customer" header :test #'string=))
         (mi (position "comment" header :test #'string=))
         (by-category (make-hash-table :test 'equal)) ; category -> #(rows quantity revenue)
         (by-customer (make-hash-table :test 'equal))
         (rows 0)
         (multiline 0))
    (declare (type fixnum rows multiline))
    (loop for rec = (funcall next-record)
          while rec
          do (let* ((qty (parse-integer (nth qi rec)))
                    (revenue (* qty (cents (nth pri rec))))
                    (agg (or (gethash (nth ci rec) by-category)
                             (setf (gethash (nth ci rec) by-category) (vector 0 0 0)))))
               (incf rows)
               (when (find-if (lambda (c) (member c '(#\Newline #\Return))) (the string (nth mi rec)))
                 (incf multiline))
               (incf (svref agg 0))
               (incf (svref agg 1) qty)
               (incf (svref agg 2) revenue)
               (incf (gethash (nth ui rec) by-customer 0) revenue)))
    (format t "rows=~D~%multiline=~D~%" rows multiline)
    (let ((categories '()))
      (maphash (lambda (k v) (push (cons k v) categories)) by-category)
      (loop for (name . agg) in (sort categories #'string< :key #'car)
            do (format t "~A|~D|~D|~A~%" name (svref agg 0) (svref agg 1) (money (svref agg 2)))))
    (let ((best-name nil) (best 0))
      (maphash (lambda (name revenue)
                 (when (or (null best-name) (> revenue best)
                           (and (= revenue best) (string< name best-name)))
                   (setf best-name name best revenue)))
               by-customer)
      (format t "top_customer=~A|~A~%" best-name (money best)))
    (finish-output))))

#-bench-image (main)
