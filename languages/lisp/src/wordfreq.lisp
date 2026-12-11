;;;; Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
;;;;
;;;; Approach: the file is read in one READ-SEQUENCE into an octet vector. A scanner copies each
;;;; run of ASCII letters, lower-cased, into a reusable string buffer and looks it up in an
;;;; EQUAL hash table. Only a word seen for the first time is copied into a fresh string (the
;;;; key); repeats allocate nothing. Distinct words are then sorted by count descending, then
;;;; word ascending (STRING< compares character codes, i.e. byte-wise for ASCII).
;;;;
;;;; Common Lisp notes: the table values are one-element conses holding the count, so a repeat
;;;; is a single GETHASH plus an INCF on the cell (no second lookup to store the new count, and
;;;; the temporary buffer is never stored as a key). See hello.lisp for the script/image dual
;;;; use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defun read-file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((data (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence data in)
      data)))

(defun count-words (data)
  "Return (values table total-words) for the octet vector DATA."
  (declare (type (simple-array (unsigned-byte 8) (*)) data))
  (let ((table (make-hash-table :test 'equal :size 65536))
        (word (make-array 32 :element-type 'base-char :adjustable t :fill-pointer 0))
        (total 0)
        (i 0)
        (len (length data)))
    (declare (type fixnum total i len))
    (flet ((letterp (b)
             (declare (type (unsigned-byte 8) b))
             (or (<= 65 b 90) (<= 97 b 122))))
      (declare (inline letterp))
      (loop
        ;; skip separators
        (loop while (and (< i len) (not (letterp (aref data i)))) do (incf i))
        (when (>= i len) (return))
        ;; collect one word, lower-cased (setting bit 5 lower-cases an ASCII letter)
        (setf (fill-pointer word) 0)
        (loop while (and (< i len) (letterp (aref data i)))
              do (vector-push-extend (code-char (logior (aref data i) 32)) word)
                 (incf i))
        (incf total)
        (let ((cell (gethash word table)))
          (if cell
              (incf (the fixnum (car cell)))
              (setf (gethash (coerce word 'simple-base-string) table) (list 1))))))
    (values table total)))

(defun main ()
  (multiple-value-bind (table total)
      (count-words (read-file-octets (second sb-ext:*posix-argv*)))
    (let ((entries '()))
      (maphash (lambda (w cell) (push (cons w (car cell)) entries)) table)
      (setf entries
            (sort entries (lambda (a b)
                            (let ((ca (cdr a)) (cb (cdr b)))
                              (declare (type fixnum ca cb))
                              (or (> ca cb)
                                  (and (= ca cb) (string< (car a) (car b))))))))
      (format t "total=~D~%unique=~D~%" total (hash-table-count table))
      (loop for (w . c) in entries
            repeat 10
            do (format t "~A ~D~%" w c))
      (finish-output))))

#-bench-image (main)
