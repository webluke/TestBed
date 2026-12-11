;;;; Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
;;;;
;;;; Approach: the file is read in one READ-SEQUENCE as a UTF-8 decoded string and parsed by a
;;;; hand-written recursive-descent parser (RFC 8259). Objects become alists with string keys,
;;;; arrays lists, true/false/null the keywords :TRUE/:FALSE/:NULL. Integers stay integers;
;;;; numbers with a fraction or exponent are built from their exact decimal value (integer
;;;; mantissa times a power of ten, a rational) and rounded once to a DOUBLE-FLOAT. \uXXXX
;;;; surrogate pairs are combined into one character. Statistics use EQUAL hash tables; the
;;;; output file is written by a small serializer.
;;;;
;;;; Common Lisp notes: neither ANSI CL nor SBCL's bundled contribs include JSON support, so
;;;; parser and serializer are written here. A Lisp character is a Unicode code point, so
;;;; LENGTH of a decoded note is its code-point count. score_sum is rounded to cents from the
;;;; exact binary value of the double sum (RATIONAL + ROUND), as C's printf("%.2f") does. See
;;;; hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defun read-file-string (path)
  (with-open-file (in path :external-format :utf-8)
    (let* ((buffer (make-string (file-length in)))
           (end (read-sequence buffer in)))
      (if (= end (length buffer)) buffer (subseq buffer 0 end)))))

;;; ------------------------------------------------------------------------------------------
;;; Parser

(defun parse-json (text)
  (declare (type simple-string text))
  (let ((pos 0)
        (len (length text)))
    (declare (type fixnum pos len))
    (labels ((fail (msg) (error "invalid JSON at character ~D: ~A" pos msg))
             (peek () (if (< pos len) (schar text pos) (code-char 0)))
             (skip-ws ()
               (loop while (and (< pos len) (member (schar text pos) '(#\Space #\Newline #\Return #\Tab)))
                     do (incf pos)))
             (expect (ch)
               (unless (char= (peek) ch) (fail (format nil "expected '~C'" ch)))
               (incf pos))
             (value ()
               (skip-ws)
               (let ((ch (peek)))
                 (case ch
                   (#\{ (incf pos) (object))
                   (#\[ (incf pos) (array))
                   (#\" (incf pos) (str))
                   (#\t (literal "true" :true))
                   (#\f (literal "false" :false))
                   (#\n (literal "null" :null))
                   (t (if (or (char= ch #\-) (char<= #\0 ch #\9)) (num) (fail "unexpected character"))))))
             (literal (word result)
               (let ((end (+ pos (length word))))
                 (unless (and (<= end len) (string= word text :start2 pos :end2 end)) (fail "bad literal"))
                 (setf pos end)
                 result))
             (object ()
               (skip-ws)
               (if (char= (peek) #\})
                   (progn (incf pos) '())
                   (loop collect (progn (skip-ws)
                                        (expect #\")
                                        (let ((key (str)))
                                          (skip-ws)
                                          (expect #\:)
                                          (cons key (value))))
                         do (skip-ws)
                            (case (peek)
                              (#\, (incf pos))
                              (#\} (incf pos) (loop-finish))
                              (t (fail "expected ',' or '}'"))))))
             (array ()
               (skip-ws)
               (if (char= (peek) #\])
                   (progn (incf pos) '())
                   (loop collect (value)
                         do (skip-ws)
                            (case (peek)
                              (#\, (incf pos))
                              (#\] (incf pos) (loop-finish))
                              (t (fail "expected ',' or ']'"))))))
             (hex4 ()
               (when (> (+ pos 4) len) (fail "short \\u escape"))
               (prog1 (or (parse-integer text :start pos :end (+ pos 4) :radix 16 :junk-allowed t)
                          (fail "bad \\u escape"))
                 (incf pos 4)))
             (str ()
               ;; POS is just after the opening quote. Fast path: no escapes -> one SUBSEQ.
               (let ((start pos))
                 (loop
                   (when (>= pos len) (fail "unterminated string"))
                   (let ((ch (schar text pos)))
                     (cond ((char= ch #\") (incf pos) (return (subseq text start (1- pos))))
                           ((char= ch #\\) (return (escaped-string start)))
                           ((< (char-code ch) 32) (fail "control character in string"))
                           (t (incf pos)))))))
             (escaped-string (start)
               (with-output-to-string (out)
                 (write-string text out :start start :end pos)
                 (loop
                   (when (>= pos len) (fail "unterminated string"))
                   (let ((ch (schar text pos)))
                     (incf pos)
                     (cond ((char= ch #\") (return))
                           ((char/= ch #\\) (write-char ch out))
                           (t
                            (let ((esc (peek)))
                              (incf pos)
                              (case esc
                                ((#\" #\\ #\/) (write-char esc out))
                                (#\b (write-char #\Backspace out))
                                (#\f (write-char #\Page out))
                                (#\n (write-char #\Newline out))
                                (#\r (write-char #\Return out))
                                (#\t (write-char #\Tab out))
                                (#\u (let ((code (hex4)))
                                       ;; a high surrogate followed by \u + low surrogate = one code point
                                       (when (and (<= #xD800 code #xDBFF)
                                                  (< (+ pos 1) len)
                                                  (char= (schar text pos) #\\)
                                                  (char= (schar text (1+ pos)) #\u))
                                         (let ((save pos))
                                           (incf pos 2)
                                           (let ((low (hex4)))
                                             (if (<= #xDC00 low #xDFFF)
                                                 (setf code (+ #x10000 (ash (- code #xD800) 10) (- low #xDC00)))
                                                 (setf pos save)))))
                                       (write-char (code-char code) out)))
                                (t (fail "bad escape"))))))))))
             (digits ()
               ;; Read a run of digits; return (values integer digit-count).
               (let ((start pos) (n 0))
                 (loop while (and (< pos len) (char<= #\0 (schar text pos) #\9))
                       do (setf n (+ (* n 10) (- (char-code (schar text pos)) 48)))
                          (incf pos))
                 (values n (- pos start))))
             (num ()
               ;; -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
               (let ((negative (when (char= (peek) #\-) (incf pos) t))
                     (int-start pos))
                 (multiple-value-bind (mantissa int-digits) (digits)
                   (when (or (zerop int-digits)
                             (and (> int-digits 1) (char= (schar text int-start) #\0)))
                     (fail "bad number"))
                   (let ((exponent 0) (exact t))
                     (when (char= (peek) #\.)
                       (incf pos)
                       (multiple-value-bind (frac frac-digits) (digits)
                         (when (zerop frac-digits) (fail "bad fraction"))
                         (setf mantissa (+ (* mantissa (expt 10 frac-digits)) frac)
                               exponent (- frac-digits)
                               exact nil)))
                     (when (char-equal (peek) #\e)
                       (incf pos)
                       (let ((sign (case (peek) (#\- (incf pos) -1) (#\+ (incf pos) 1) (t 1))))
                         (multiple-value-bind (e e-digits) (digits)
                           (when (zerop e-digits) (fail "bad exponent"))
                           (setf exponent (+ exponent (* sign (min e 100000)))
                                 exact nil))))
                     (when negative (setf mantissa (- mantissa)))
                     (if exact
                         mantissa
                         ;; exact rational value, rounded once to the nearest double
                         (coerce (* mantissa (expt 10 exponent)) 'double-float)))))))
      (let ((result (value)))
        (skip-ws)
        (unless (= pos len) (fail "trailing data"))
        result))))

(defun field (key object)
  (cdr (assoc key object :test #'string=)))

;;; ------------------------------------------------------------------------------------------
;;; Serializer

(defun write-json-string (string out)
  (write-char #\" out)
  (loop for ch across string
        do (case ch
             (#\" (write-string "\\\"" out))
             (#\\ (write-string "\\\\" out))
             (t (if (< (char-code ch) 32)
                    (format out "\\u~4,'0X" (char-code ch))
                    (write-char ch out)))))
  (write-char #\" out))

(defun write-json-number (x out)
  (if (integerp x)
      (format out "~D" x)
      (let ((*read-default-float-format* 'double-float)) ; prints 95.5, not 95.5d0
        (prin1 (float x 1d0) out))))

;;; ------------------------------------------------------------------------------------------

(defun main ()
  (destructuring-bind (src dst) (rest sb-ext:*posix-argv*)
    (let* ((doc (parse-json (read-file-string src)))
           (records (field "records" doc))
           (tags (make-hash-table :test 'equal))
           (cities (make-hash-table :test 'equal))
           (count 0) (active 0) (score-sum 0d0) (note-codepoints 0))
      (declare (type fixnum count active note-codepoints) (type double-float score-sum))
      (dolist (r records)
        (incf count)
        (when (eq (field "active" r) :true) (incf active))
        (incf score-sum (float (field "score" r) 1d0))
        (dolist (tag (field "tags" r)) (setf (gethash tag tags) t))
        (let ((notes (field "notes" r)))
          (when (stringp notes) (incf note-codepoints (length notes))))
        (incf (the fixnum (gethash (field "city" (field "address" r)) cities 0))))
      (let ((top '())
            (picked (remove-if-not (lambda (r) (and (eq (field "active" r) :true)
                                                    (>= (field "score" r) 90)))
                                   records)))
        (maphash (lambda (city n) (push (cons city n) top)) cities)
        (setf top (sort top (lambda (a b) (or (> (cdr a) (cdr b))
                                              (and (= (cdr a) (cdr b)) (string< (car a) (car b)))))))
        (setf picked (sort picked (lambda (a b)
                                    (let ((sa (field "score" a)) (sb (field "score" b)))
                                      (or (> sa sb)
                                          (and (= sa sb) (< (field "id" a) (field "id" b))))))))
        (with-open-file (out dst :direction :output :if-exists :supersede :external-format :utf-8)
          (write-char #\[ out)
          (loop for r in picked
                for first = t then nil
                do (unless first (write-char #\, out))
                   (write-string "{\"id\":" out)
                   (write-json-number (field "id" r) out)
                   (write-string ",\"name\":" out)
                   (write-json-string (field "name" r) out)
                   (write-string ",\"city\":" out)
                   (write-json-string (field "city" (field "address" r)) out)
                   (write-string ",\"score\":" out)
                   (write-json-number (field "score" r) out)
                   (write-char #\} out))
          (write-char #\] out))
        (multiple-value-bind (dollars cents) (floor (round (* (rational score-sum) 100)) 100)
          (format t "records=~D~%active=~D~%score_sum=~D.~2,'0D~%unique_tags=~D~%note_codepoints=~D~%"
                  count active dollars cents (hash-table-count tags) note-codepoints))
        (loop for (city . n) in top
              repeat 5
              do (format t "city=~A ~D~%" city n))
        (finish-output)))))

#-bench-image (main)
