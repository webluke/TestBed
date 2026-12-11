;;;; Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
;;;;
;;;; Approach: two-dimensional (simple-array double-float (* *)) matrices filled row-major from
;;;; the shared Park-Miller LCG (seed 42, A first, then B from the same generator). C = A x B is
;;;; computed with the cache-friendly i-k-j loop order; then trace and total sum are taken.
;;;;
;;;; Common Lisp notes: arrays specialised on DOUBLE-FLOAT store raw (unboxed) doubles, and the
;;;; declarations let SBCL keep the inner loop in floating-point registers. The LCG product
;;;; (< 2^47) is an exact fixnum. See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(deftype matrix () '(simple-array double-float (* *)))

(defconstant +modulus+ 2147483647)

(defun make-lcg (seed)
  "Return a closure that yields the next Park-Miller value on each call."
  (let ((state seed))
    (declare (type (integer 1 2147483646) state))
    (lambda ()
      (setf state (mod (* state 48271) +modulus+)))))

(defun random-matrix (n next)
  (declare (type fixnum n) (type function next))
  (let ((m (make-array (list n n) :element-type 'double-float)))
    (dotimes (i n m)
      (dotimes (j n)
        (setf (aref m i j)
              (/ (float (the fixnum (funcall next)) 1d0) 2147483647d0))))))

(defun multiply (a b n)
  (declare (type matrix a b) (type fixnum n))
  (let ((c (make-array (list n n) :element-type 'double-float :initial-element 0d0)))
    (dotimes (i n c)
      (dotimes (k n)
        (let ((aik (aref a i k)))
          (dotimes (j n)
            (incf (aref c i j) (* aik (aref b k j)))))))))

(defun main ()
  (let* ((n (parse-integer (second sb-ext:*posix-argv*)))
         (next (make-lcg 42))
         (a (random-matrix n next))
         (b (random-matrix n next))
         (c (multiply a b n))
         (diagonal 0d0)
         (sum 0d0))
    (declare (type fixnum n) (type matrix c) (type double-float diagonal sum))
    (dotimes (i n)
      (incf diagonal (aref c i i))
      (dotimes (j n)
        (incf sum (aref c i j))))
    (format t "trace=~,6F~%sum=~,6F~%" diagonal sum)
    (finish-output)))

#-bench-image (main)
