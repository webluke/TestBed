;;;; Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
;;;;
;;;; Third-party variant "data-yason-clcsv-ppcre": YASON (Quicklisp 2026-11-29) parses the file
;;;; and writes the output, instead of the stdlib row's hand-written parser and serializer.
;;;; YASON:PARSE reads from the UTF-8 file stream: objects become EQUAL hash tables, arrays lists,
;;;; true T, false and null NIL; integers stay integers and other numbers are read by the Lisp
;;;; reader as DOUBLE-FLOATs (SBCL's reader rounds correctly). \uXXXX surrogate pairs are combined
;;;; into one character, so LENGTH of a decoded note is its code-point count. The output is
;;;; written with YASON's streaming encoder (WITH-ARRAY / WITH-OBJECT). score_sum is rounded to
;;;; cents from the exact binary value of the double sum (RATIONAL + ROUND), as in the stdlib row.
;;;;
;;;; Built into an executable image like the sbcl-image row: languages/lisp/third-party/env.lisp
;;;; loads the project-local Quicklisp first, so the QUICKLOAD below only loads compiled files.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :yason :silent t))

(defun main ()
  (destructuring-bind (src dst) (rest sb-ext:*posix-argv*)
    (let* ((doc (with-open-file (in src :external-format :utf-8)
                  (yason:parse in)))
           (records (gethash "records" doc))
           (tags (make-hash-table :test 'equal))
           (cities (make-hash-table :test 'equal))
           (count 0) (active 0) (score-sum 0d0) (note-codepoints 0))
      (declare (type fixnum count active note-codepoints) (type double-float score-sum))
      (flet ((city (r) (gethash "city" (gethash "address" r))))
        (dolist (r records)
          (incf count)
          (when (eq (gethash "active" r) t) (incf active))
          (incf score-sum (float (gethash "score" r) 1d0))
          (dolist (tag (gethash "tags" r)) (setf (gethash tag tags) t))
          (let ((notes (gethash "notes" r)))
            (when (stringp notes) (incf note-codepoints (length notes))))
          (incf (the fixnum (gethash (city r) cities 0))))
        (let ((top '())
              (picked (remove-if-not (lambda (r) (and (eq (gethash "active" r) t)
                                                      (>= (gethash "score" r) 90)))
                                     records)))
          (maphash (lambda (city n) (push (cons city n) top)) cities)
          (setf top (sort top (lambda (a b) (or (> (cdr a) (cdr b))
                                                (and (= (cdr a) (cdr b)) (string< (car a) (car b)))))))
          (setf picked (sort picked (lambda (a b)
                                      (let ((sa (gethash "score" a)) (sb (gethash "score" b)))
                                        (or (> sa sb)
                                            (and (= sa sb) (< (gethash "id" a) (gethash "id" b))))))))
          (with-open-file (out dst :direction :output :if-exists :supersede :external-format :utf-8)
            (yason:with-output (out)
              (yason:with-array ()
                (dolist (r picked)
                  (yason:with-object ()
                    (yason:encode-object-element "id" (gethash "id" r))
                    (yason:encode-object-element "name" (gethash "name" r))
                    (yason:encode-object-element "city" (city r))
                    (yason:encode-object-element "score" (gethash "score" r)))))))
          (multiple-value-bind (dollars cents) (floor (round (* (rational score-sum) 100)) 100)
            (format t "records=~D~%active=~D~%score_sum=~D.~2,'0D~%unique_tags=~D~%note_codepoints=~D~%"
                    count active dollars cents (hash-table-count tags) note-codepoints))
          (loop for (city . n) in top
                repeat 5
                do (format t "city=~A ~D~%" city n))
          (finish-output))))))

#-bench-image (main)
