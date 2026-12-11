;;;; Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
;;;;
;;;; Approach: every formula is split into tokens by a hand-written scanner and parsed by
;;;; recursive descent (one function per grammar level) into a small tree of lists:
;;;;   (:num d) (:ref key) (:range c1 r1 c2 r2) (:neg x) (:bin op a b) (:fn name args)
;;;; The defined cells a formula mentions (refs and range members, in every IF branch) are its
;;;; static dependencies. Cells are evaluated in dependency order with Kahn's algorithm: an
;;;; explicit queue, no recursion over cells, so the 10,000-cell chain cannot exhaust the stack.
;;;; Formula cells the queue never reaches are on, or downstream of, a cycle: #CYCLE. Recursion is
;;;; only used inside one formula's tree, whose depth is bounded by the formula's text.
;;;;
;;;; Values are DOUBLE-FLOATs or one of the keywords :CYCLE, :DIV0, :NUM.
;;;;
;;;; Common Lisp notes:
;;;;  * Number literals are turned into an exact rational (integer part + fraction / 10^k) and
;;;;    COERCEd to DOUBLE-FLOAT, which SBCL rounds correctly; the reader is not used.
;;;;  * SBCL traps floating-point overflow and invalid operations by default (they would signal
;;;;    errors); evaluation runs with those traps masked so 10^400 gives infinity, which the
;;;;    spec turns into #NUM. EXPT of a negative double to a non-integer power returns a COMPLEX
;;;;    in CL (C's pow gives NaN): that is #NUM too.
;;;;  * %.10g formatting is done exactly: RATIONAL gives the double's exact value, which is
;;;;    scaled by a power of ten and rounded with ROUND (half-even, like C's printf on an exact
;;;;    tie), so there is no dependence on FORMAT's float printing.
;;;; See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 1) (safety 1)))

(defun col-index (s start end)
  "Column number of the letters S[START, END): A=1 ... Z=26, AA=27 ..."
  (let ((n 0))
    (loop for i from start below end
          do (setf n (+ (* n 26) (- (char-code (char s i)) 64))))
    n))

(defun cell-key (col row) (logior (ash col 32) row))

(defun decimal-to-double (s start end)
  "Correctly rounded double of the decimal number S[START, END): [0-9]+(.[0-9]+)?, optional -."
  (let* ((neg (char= (char s start) #\-))
         (start (if neg (1+ start) start))
         (dot (position #\. s :start start :end end))
         (value (if dot
                    (+ (parse-integer s :start start :end dot)
                       (/ (parse-integer s :start (1+ dot) :end end) (expt 10 (- end dot 1))))
                    (parse-integer s :start start :end end))))
    (coerce (if neg (- value) value) 'double-float)))

;;; ---- tokenizer ----

(defun tokenize (s)
  "A vector of tokens: (:num d) (:ref col row) (:fn name) (:op string)."
  (let ((tokens (make-array 16 :adjustable t :fill-pointer 0))
        (pos 0)
        (len (length s)))
    (flet ((emit (tok) (vector-push-extend tok tokens)))
      (loop
        (loop while (and (< pos len) (char= (char s pos) #\Space)) do (incf pos))
        (when (>= pos len) (return tokens))
        (let ((c (char s pos)))
          (cond
            ((digit-char-p c)
             (let ((start pos))
               (loop while (and (< pos len) (digit-char-p (char s pos))) do (incf pos))
               (when (and (< (1+ pos) len) (char= (char s pos) #\.) (digit-char-p (char s (1+ pos))))
                 (incf pos)
                 (loop while (and (< pos len) (digit-char-p (char s pos))) do (incf pos)))
               (emit (list :num (decimal-to-double s start pos)))))
            ((char<= #\A c #\Z)
             (let ((start pos))
               (loop while (and (< pos len) (char<= #\A (char s pos) #\Z)) do (incf pos))
               (let ((letters-end pos))
                 (if (and (< pos len) (digit-char-p (char s pos)))
                     (progn
                       (loop while (and (< pos len) (digit-char-p (char s pos))) do (incf pos))
                       (emit (list :ref (col-index s start letters-end)
                                   (parse-integer s :start letters-end :end pos))))
                     (emit (list :fn (subseq s start letters-end)))))))
            ((and (< (1+ pos) len)
                  (member (subseq s pos (+ pos 2)) '("<>" "<=" ">=") :test #'string=))
             (emit (list :op (subseq s pos (+ pos 2))))
             (incf pos 2))
            ((find c "+-*/^(),:<>=")
             (emit (list :op (string c)))
             (incf pos))
            (t (error "bad character ~S in formula ~S" c s))))))))

;;; ---- parser: recursive descent over the token vector ----

(defun parse-formula (text)
  (let ((toks (tokenize text))
        (i 0))
    (labels ((peek () (if (< i (length toks)) (aref toks i) '(:end)))
             (take-op (&rest ops)
               (let ((tok (peek)))
                 (when (and (eq (first tok) :op) (member (second tok) ops :test #'string=))
                   (incf i)
                   (second tok))))
             (expect (op) (unless (take-op op) (error "expected ~A in ~S" op text)))
             (op-keyword (op) (intern op :keyword))
             (compare ()
               (let ((a (additive))
                     (op (take-op "<" ">" "<=" ">=" "=" "<>")))
                 (if op (list :bin (op-keyword op) a (additive)) a)))
             (additive ()
               (let ((a (term)))
                 (loop for op = (take-op "+" "-")
                       while op
                       do (setf a (list :bin (op-keyword op) a (term))))
                 a))
             (term ()
               (let ((a (unary)))
                 (loop for op = (take-op "*" "/")
                       while op
                       do (setf a (list :bin (op-keyword op) a (unary))))
                 a))
             (unary ()
               (if (take-op "-") (list :neg (unary)) (power)))
             (power ()
               (let ((base (primary)))
                 (if (take-op "^")
                     (list :bin :^ base (unary))       ; right-associative; exponent may be negated
                     base)))
             (primary ()
               (let ((tok (peek)))
                 (incf i)
                 (case (first tok)
                   (:num tok)
                   (:ref (list :ref (cell-key (second tok) (third tok))))
                   (:fn (expect "(")
                        (let ((args (list (argument))))
                          (loop while (take-op ",") do (push (argument) args))
                          (expect ")")
                          (list :fn (intern (second tok) :keyword) (nreverse args))))
                   (t (unless (equal tok '(:op "(")) (error "unexpected token ~S in ~S" tok text))
                      (prog1 (compare) (expect ")"))))))
             (argument ()
               (let ((tok (peek)))
                 (if (and (eq (first tok) :ref) (< (+ i 2) (length toks))
                          (equal (aref toks (1+ i)) '(:op ":")))
                     (let ((end (aref toks (+ i 2))))
                       (incf i 3)
                       (list :range (min (second tok) (second end)) (min (third tok) (third end))
                             (max (second tok) (second end)) (max (third tok) (third end))))
                     (compare)))))
      (prog1 (compare)
        (unless (= i (length toks)) (error "trailing tokens in ~S" text))))))

;;; ---- output formatting: C's %.10g ----

(defun format-g10 (x)
  (when (zerop x) (return-from format-g10 "0"))      ; 0 and -0
  (let* ((v (abs (rational x)))
         (e (floor (log (abs x) 10d0))))
    ;; make 10^e <= v < 10^(e+1) exact
    (loop while (< v (expt 10 e)) do (decf e))
    (loop while (>= v (expt 10 (1+ e))) do (incf e))
    (let ((digits (round (* v (expt 10 (- 9 e))))))   ; 10 significant digits
      (when (= digits (expt 10 10))
        (setf digits (expt 10 9))
        (incf e))
      (flet ((trim (s)
               (let ((end (length s)))
                 (when (find #\. s)
                   (loop while (char= (char s (1- end)) #\0) do (decf end))
                   (when (char= (char s (1- end)) #\.) (decf end)))
                 (subseq s 0 end))))
        (concatenate 'string
                     (if (minusp x) "-" "")
                     (if (<= -4 e 9)
                         (let ((decimals (- 9 e)))
                           (multiple-value-bind (whole frac) (floor digits (expt 10 decimals))
                             (trim (format nil "~D.~v,'0D" whole decimals frac))))
                         (multiple-value-bind (first rest) (floor digits (expt 10 9))
                           (format nil "~Ae~A~2,'0D" (trim (format nil "~D.~9,'0D" first rest))
                                   (if (minusp e) "-" "+") (abs e)))))))))

(defun format-value (v)
  (case v (:cycle "#CYCLE") (:div0 "#DIV/0") (:num "#NUM") (t (format-g10 v))))

;;; ---- main ----

(defun main ()
  (let ((refs (make-array 1024 :adjustable t :fill-pointer 0))
        (cols (make-array 1024 :adjustable t :fill-pointer 0))
        (rows (make-array 1024 :adjustable t :fill-pointer 0))
        (contents (make-array 1024 :adjustable t :fill-pointer 0))
        (index (make-hash-table)))                     ; cell key -> position in the file
    (with-open-file (in (second sb-ext:*posix-argv*) :external-format :utf-8)
      (loop for line = (read-line in nil)
            while line
            do (let* ((eqpos (position #\= line))
                      (letters-end (position-if #'digit-char-p line :end eqpos))
                      (col (col-index line 0 letters-end))
                      (row (parse-integer line :start letters-end :end eqpos)))
                 (setf (gethash (cell-key col row) index) (fill-pointer refs))
                 (vector-push-extend (subseq line 0 eqpos) refs)
                 (vector-push-extend col cols)
                 (vector-push-extend row rows)
                 (vector-push-extend (subseq line (1+ eqpos)) contents))))
    (let* ((n (length refs))
           (values (make-array n :initial-element nil))
           (asts (make-array n :initial-element nil))
           (deps (make-array n :initial-element nil))
           (formulas 0))
      (labels ((range-cells (node)
                 ;; defined cells of a range, row-major: rows top to bottom, columns left to right
                 (destructuring-bind (c1 r1 c2 r2) (rest node)
                   (loop for r from r1 to r2
                         nconc (loop for c from c1 to c2
                                     for j = (gethash (cell-key c r) index)
                                     when j collect j))))
               (collect (node)
                 (ecase (first node)
                   (:num '())
                   (:ref (let ((j (gethash (second node) index))) (and j (list j))))
                   (:range (range-cells node))
                   (:neg (collect (second node)))
                   (:bin (append (collect (third node)) (collect (fourth node))))
                   (:fn (loop for a in (third node) append (collect a)))))
               (finite (r)
                 (if (and (realp r) (not (sb-ext:float-infinity-p r)) (not (sb-ext:float-nan-p r)))
                     r
                     :num))
               (ev (node)
                 (ecase (first node)
                   (:num (second node))
                   (:ref (let ((j (gethash (second node) index)))
                           (if j (aref values j) 0d0)))
                   (:neg (let ((x (ev (second node)))) (if (keywordp x) x (- x))))
                   (:fn (call (second node) (third node)))
                   (:bin
                    (let ((a (ev (third node))))
                      (when (keywordp a) (return-from ev a))
                      (let ((b (ev (fourth node))))
                        (when (keywordp b) (return-from ev b))
                        (flet ((truth (p) (if p 1d0 0d0)))
                          (ecase (second node)
                            (:+ (finite (+ a b)))
                            (:- (finite (- a b)))
                            (:* (finite (* a b)))
                            (:/ (if (zerop b) :div0 (finite (/ a b))))
                            (:^ (finite (expt a b)))
                            (:< (truth (< a b)))
                            (:> (truth (> a b)))
                            (:<= (truth (<= a b)))
                            (:>= (truth (>= a b)))
                            (:= (truth (= a b)))
                            (:<> (truth (/= a b))))))))))
               (arg-values (args)
                 ;; the numbers of SUM/AVG/MIN/MAX arguments in order, or the first error
                 (let ((out '()))
                   (dolist (a args (nreverse out))
                     (if (eq (first a) :range)
                         (dolist (j (range-cells a))
                           (let ((v (aref values j)))
                             (when (keywordp v) (return-from arg-values v))
                             (push v out)))
                         (let ((v (ev a)))
                           (when (keywordp v) (return-from arg-values v))
                           (push v out))))))
               (call (name args)
                 (case name
                   (:if (let ((c (ev (first args))))
                          (cond ((keywordp c) c)
                                ((/= c 0) (ev (second args)))      ; only the chosen branch
                                (t (ev (third args))))))
                   (:abs (let ((x (ev (first args)))) (if (keywordp x) x (abs x))))
                   (:round
                    (let ((x (ev (first args))))
                      (when (keywordp x) (return-from call x))
                      (let ((d (ev (second args))))
                        (when (keywordp d) (return-from call d))
                        (let ((k (truncate d)))
                          (when (> (abs k) 15) (return-from call :num))
                          (let* ((m (coerce (expt 10 (abs k)) 'double-float))
                                 (tt (if (>= k 0) (+ (* (abs x) m) 0.5d0) (+ (/ (abs x) m) 0.5d0))))
                            (when (eq (finite tt) :num) (return-from call :num))
                            (let ((r (if (>= k 0) (/ (ffloor tt) m) (* (ffloor tt) m))))
                              (if (< x 0) (- r) r)))))))
                   (t
                    (let ((vs (arg-values args)))
                      (when (keywordp vs) (return-from call vs))
                      (ecase name
                        ((:sum :avg)
                         (let ((s 0d0))
                           (dolist (v vs) (setf s (+ s v)))
                           (when (eq name :avg)
                             (when (null vs) (return-from call :div0))
                             (setf s (/ s (length vs))))
                           (finite s)))
                        (:min (if vs (reduce #'min vs) 0d0))
                        (:max (if vs (reduce #'max vs) 0d0))))))))
        ;; parse, and collect each formula's distinct dependencies
        (dotimes (i n)
          (let ((content (aref contents i)))
            (if (and (plusp (length content)) (char= (char content 0) #\=))
                (let ((ast (parse-formula (subseq content 1))))
                  (incf formulas)
                  (setf (aref asts i) ast)
                  (let ((ds (sort (collect ast) #'<)))
                    (setf (aref deps i)
                          (loop for (a . more) on ds
                                unless (and more (= a (first more))) collect a))))
                (setf (aref values i) (decimal-to-double content 0 (length content))))))
        ;; Kahn's algorithm over the formula cells
        (let ((waiting (make-array n :element-type 'fixnum :initial-element 0))
              (users (make-array n :initial-element nil))
              (queue (make-array n :element-type 'fixnum))
              (head 0) (tail 0))
          (dotimes (i n)
            (when (aref asts i)
              (dolist (j (aref deps i))
                (when (aref asts j)                      ; number cells are ready from the start
                  (incf (aref waiting i))
                  (push i (aref users j))))))
          (dotimes (i n)
            (when (and (aref asts i) (zerop (aref waiting i)))
              (setf (aref queue tail) i)
              (incf tail)))
          (sb-int:with-float-traps-masked (:overflow :invalid :inexact :divide-by-zero)
            (loop while (< head tail)
                  do (let ((i (aref queue head)))
                       (incf head)
                       (setf (aref values i) (ev (aref asts i)))
                       (dolist (u (aref users i))
                         (when (zerop (decf (aref waiting u)))
                           (setf (aref queue tail) u)
                           (incf tail))))))))
      (let ((cycles 0) (errors 0))
        (dotimes (i n)
          (unless (aref values i)
            (setf (aref values i) :cycle)
            (incf cycles))
          (when (keywordp (aref values i)) (incf errors)))
        (format t "cells=~D~%formulas=~D~%errors=~D~%cycles=~D~%" n formulas errors cycles)
        (loop for i from 0 below n by 97
              do (format t "cell ~A ~A~%" (aref refs i) (format-value (aref values i))))
        ;; per column: number values summed in ascending row order, errors counted
        (let ((by-col (make-hash-table)))
          (dotimes (i n) (push i (gethash (aref cols i) by-col)))
          (dolist (c (sort (loop for c being the hash-keys of by-col collect c) #'<))
            (let ((cells (sort (copy-list (gethash c by-col)) #'< :key (lambda (i) (aref rows i))))
                  (s 0d0) (errs 0))
              (sb-int:with-float-traps-masked (:overflow :invalid :inexact)
                (dolist (i cells)
                  (let ((v (aref values i)))
                    (if (keywordp v) (incf errs) (setf s (+ s v))))))
              (let ((ref (aref refs (first cells))))
                (format t "col ~A ~A ~D~%" (subseq ref 0 (position-if #'digit-char-p ref))
                        (format-g10 s) errs))))))
      (finish-output))))

#-bench-image (main)
