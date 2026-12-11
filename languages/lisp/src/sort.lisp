;;;; Task: sort - generate N LCG integers (seed 12345), sort them, print statistics.
;;;;
;;;; Approach: the values are appended with VECTOR-PUSH-EXTEND to an adjustable vector with a
;;;; fill pointer (Common Lisp's growable array), which is then sorted with the standard SORT
;;;; and #'<. min/max/median are read by index; the checksum is a single pass.
;;;;
;;;; Common Lisp notes: the vector is specialised on FIXNUM so the values are stored unboxed.
;;;; SORT on a vector is an in-place, non-consing heapsort in SBCL; STABLE-SORT (a merge sort
;;;; with a temporary buffer) was measured ~2x faster here, but SORT is the plain standard
;;;; choice a developer reaches for, so it is what is benchmarked. See hello.lisp for the
;;;; script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defun main ()
  (let* ((n (parse-integer (second sb-ext:*posix-argv*)))
         (numbers (make-array 16 :element-type 'fixnum :adjustable t :fill-pointer 0))
         (state 12345)
         (checksum 0))
    (declare (type fixnum n checksum) (type (integer 1 2147483646) state))
    (dotimes (i n)
      (setf state (mod (* state 48271) 2147483647))
      (vector-push-extend state numbers))
    (setf numbers (sort numbers #'<))
    (dotimes (i n)
      (incf checksum (* (mod (the fixnum (aref numbers i)) 1000) (mod i 1000))))
    (format t "min=~D~%max=~D~%median=~D~%checksum=~D~%"
            (aref numbers 0) (aref numbers (1- n)) (aref numbers (floor n 2)) checksum)
    (finish-output)))

#-bench-image (main)
