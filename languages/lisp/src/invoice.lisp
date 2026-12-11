;;;; Task: invoice - an invoice run with exact integer money.
;;;;
;;;; Approach: the four small files (customers, products, tax rates, discount tiers) go into EQUAL
;;;; hash tables and a tier list sorted by threshold, descending. The orders file is read line by
;;;; line; each line is split on commas (no field is quoted), rejected or priced, and appended to
;;;; its customer's line list. Then the customer ids with lines are sorted, and every invoice is
;;;; written to the output file followed by the GRAND line; the summary goes to stdout.
;;;;
;;;; Money: unit prices and line amounts before rounding are integers in ten-thousandths
;;;; (parsed from the text, never through a float), everything after in cents. Lisp integers are
;;;; exact and unbounded (all values here are fixnums anyway), and FLOOR is integer division, so
;;;; the spec's half-up steps are written exactly as given: (floor (+ x (/ d 2)) d).
;;;;
;;;; Common Lisp notes: files are opened with :EXTERNAL-FORMAT :UTF-8, so a Lisp character is a
;;;; code point and names such as "さくら Müller" are copied through unchanged; STRING< compares
;;;; code points, which for the ASCII customer ids is byte order. See hello.lisp for the
;;;; script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defun split-commas (line)
  "The comma-separated fields of LINE as a list of fresh strings."
  (declare (type simple-string line))
  (loop for start of-type fixnum = 0 then (1+ comma)
        for comma = (position #\, line :start start)
        collect (subseq line start comma)
        while comma))

(defun map-rows (path fn)
  "Call FN with the field list of every data row of PATH (the header line is skipped)."
  (with-open-file (in path :external-format :utf-8)
    (read-line in nil)
    (loop for line = (read-line in nil)
          while line
          do (funcall fn (split-commas (coerce line 'simple-string))))))

(defun parse-price4 (text)
  "\"1907.4015\" -> 19074015: digits before the point x 10000 + the four digits after it."
  (let ((dot (position #\. text)))
    (+ (* 10000 (parse-integer text :end dot))
       (parse-integer text :start (1+ dot)))))

(defun cents (c)
  "Cents as <c div 100>.<c mod 100, 2 digits>."
  (multiple-value-bind (whole frac) (floor c 100)
    (format nil "~D.~2,'0D" whole frac)))

(defstruct (line (:constructor make-line (order-id sku qty price4 bp amount class)))
  order-id sku (qty 0 :type fixnum) (price4 0 :type fixnum) (bp 0 :type fixnum)
  (amount 0 :type fixnum) class)

(defun main ()
  (destructuring-bind (customers-path products-path orders-path tax-path discounts-path out-path)
      (subseq (rest sb-ext:*posix-argv*) 0 6)
    (let ((customers (make-hash-table :test 'equal))   ; id -> (name . region)
          (products (make-hash-table :test 'equal))    ; sku -> (price4 . class)
          (rates (make-hash-table :test 'equal))       ; "<region>|<class>" -> rate bp
          (tiers '())                                   ; ((min-qty . bp) ...), largest first
          (lines (make-hash-table :test 'equal))       ; customer id -> list of LINE (reversed)
          (rejected 0))
      (declare (type fixnum rejected))
      (map-rows customers-path
                (lambda (f) (setf (gethash (first f) customers) (cons (second f) (third f)))))
      (map-rows products-path
                (lambda (f) (setf (gethash (first f) products)
                                  (cons (parse-price4 (third f)) (fourth f)))))
      (map-rows tax-path
                (lambda (f) (setf (gethash (concatenate 'string (first f) "|" (second f)) rates)
                                  (parse-integer (third f)))))
      (map-rows discounts-path
                (lambda (f) (push (cons (parse-integer (first f)) (parse-integer (second f))) tiers)))
      (setf tiers (sort tiers #'> :key #'car))
      (flet ((discount-bp (qty)
               (loop for (min-qty . bp) in tiers
                     when (>= qty min-qty) do (return bp)
                     finally (return 0))))
        (map-rows orders-path
                  (lambda (f)
                    (destructuring-bind (order-id date cid sku qty-text) f
                      (declare (ignore date))
                      (let ((qty (parse-integer qty-text))
                            (product (gethash sku products)))
                        (if (or (not (nth-value 1 (gethash cid customers)))
                                (null product)
                                (not (<= 1 qty 999)))
                            (incf rejected)
                            (let* ((price4 (car product))
                                   (bp (discount-bp qty))
                                   (gross4 (* qty price4))
                                   (discount4 (floor (+ (* gross4 bp) 5000) 10000)) ; half-up to 1/10000
                                   (amount (floor (+ (- gross4 discount4) 50) 100)))  ; half-up to cents
                              (push (make-line order-id sku qty price4 bp amount (cdr product))
                                    (gethash cid lines)))))))))
      (let ((ids (sort (loop for id being the hash-keys of lines collect id) #'string<))
            (n-invoices 0) (n-lines 0) (g-sub 0) (g-tax 0)
            (largest-id "") (largest-total -1))
        (with-open-file (out out-path :direction :output :if-exists :supersede
                                      :external-format '(:utf-8 :newline :lf))
          (dolist (cid ids)
            (destructuring-bind (name . region) (gethash cid customers)
              (let ((invoice-lines (reverse (gethash cid lines)))
                    (taxable-s 0) (taxable-r 0))
                (incf n-invoices)
                (format out "INVOICE|~D|~A|~A|~A~%" n-invoices cid name region)
                (dolist (l invoice-lines)
                  (multiple-value-bind (whole frac) (floor (line-price4 l) 10000)
                    (format out "LINE|~A|~A|~D|~D.~4,'0D|~D|~A~%" (line-order-id l) (line-sku l)
                            (line-qty l) whole frac (line-bp l) (cents (line-amount l))))
                  (if (string= (line-class l) "S")
                      (incf taxable-s (line-amount l))
                      (incf taxable-r (line-amount l)))
                  (incf n-lines))
                (let* ((subtotal (+ taxable-s taxable-r))
                       (rate-s (gethash (concatenate 'string region "|S") rates))
                       (rate-r (gethash (concatenate 'string region "|R") rates))
                       (tax-s (floor (+ (* taxable-s rate-s) 5000) 10000))   ; half-up to cents
                       (tax-r (floor (+ (* taxable-r rate-r) 5000) 10000))
                       (total (+ subtotal tax-s tax-r)))
                  (format out "SUBTOTAL|~A~%" (cents subtotal))
                  (format out "TAX|S|~D|~A|~A~%" rate-s (cents taxable-s) (cents tax-s))
                  (format out "TAX|R|~D|~A|~A~%" rate-r (cents taxable-r) (cents tax-r))
                  (format out "TOTAL|~A~%END~%" (cents total))
                  (incf g-sub subtotal)
                  (incf g-tax (+ tax-s tax-r))
                  (when (> total largest-total)             ; ids ascend: the first one wins ties
                    (setf largest-id cid largest-total total))))))
          (format out "GRAND|~D|~D|~A|~A|~A~%" n-invoices n-lines
                  (cents g-sub) (cents g-tax) (cents (+ g-sub g-tax))))
        (format t "customers=~D~%invoices=~D~%lines=~D~%rejected=~D~%subtotal=~A~%tax=~A~%total=~A~%largest=~A|~A~%"
                (hash-table-count customers) n-invoices n-lines rejected
                (cents g-sub) (cents g-tax) (cents (+ g-sub g-tax))
                largest-id (cents largest-total))
        (finish-output)))))

#-bench-image (main)
