;;;; Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
;;;;
;;;; Approach: the file is read in one READ-SEQUENCE as a UTF-8 decoded string. A hand-written
;;;; RFC 4180 parser returns one record (a list of field strings) at a time: an unquoted field
;;;; runs to the next comma, CR or LF; a quoted field runs to the closing quote, "" stands for
;;;; one quote, and commas and line breaks inside are data. A record ends at CRLF (or a bare
;;;; LF). Money is integer cents throughout (Lisp integers never overflow anyway). Totals are
;;;; kept in EQUAL hash tables; categories are sorted with STRING<, which compares code points
;;;; and therefore matches UTF-8 byte order.
;;;;
;;;; Common Lisp notes: neither ANSI CL nor SBCL's contribs include a CSV reader, so the parser
;;;; is written here. See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defun read-file-string (path)
  (with-open-file (in path :external-format :utf-8)
    (let* ((buffer (make-string (file-length in)))
           (end (read-sequence buffer in)))
      (if (= end (length buffer)) buffer (subseq buffer 0 end)))))

(defun make-record-reader (text)
  "Return a function that yields the next record as a list of strings, or NIL at the end."
  (declare (type simple-string text))
  (let ((pos 0)
        (len (length text)))
    (declare (type fixnum pos len))
    (labels ((quoted-field ()
               ;; POS is just after the opening quote
               (let ((start pos))
                 (loop
                   (let ((q (or (position #\" text :start pos) (error "unterminated quoted field"))))
                     (if (and (< (1+ q) len) (char= (schar text (1+ q)) #\"))
                         (setf pos (+ q 2))                  ; doubled quote: keep scanning
                         (progn (setf pos (1+ q))
                                (let ((raw (subseq text start q)))
                                  (return (if (search "\"\"" raw) (unescape raw) raw)))))))))
             (unescape (raw)
               (with-output-to-string (out)
                 (loop with i of-type fixnum = 0
                       while (< i (length raw))
                       do (write-char (char raw i) out)
                          (incf i (if (and (char= (char raw i) #\") (< (1+ i) (length raw))) 2 1)))))
             (plain-field ()
               (let ((start pos))
                 (loop while (and (< pos len)
                                  (not (member (schar text pos) '(#\, #\Return #\Newline))))
                       do (incf pos))
                 (subseq text start pos)))
             (next-field ()
               (if (and (< pos len) (char= (schar text pos) #\"))
                   (progn (incf pos) (quoted-field))
                   (plain-field))))
      (lambda ()
        (when (< pos len)
          (loop collect (next-field) into fields
                do (cond ((>= pos len) (return fields))
                         ((char= (schar text pos) #\,) (incf pos))
                         ((char= (schar text pos) #\Return)
                          (incf pos)
                          (when (and (< pos len) (char= (schar text pos) #\Newline)) (incf pos))
                          (return fields))
                         (t (incf pos) (return fields)))))))))

(defun cents (price)
  "\"12.34\" -> 1234"
  (let ((dot (position #\. price)))
    (+ (* 100 (parse-integer price :end dot)) (parse-integer price :start (1+ dot)))))

(defun money (cents)
  (multiple-value-bind (dollars rest) (floor cents 100)
    (format nil "~D.~2,'0D" dollars rest)))

(defun main ()
  (let* ((next-record (make-record-reader (read-file-string (second sb-ext:*posix-argv*))))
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
    (finish-output)))

#-bench-image (main)
