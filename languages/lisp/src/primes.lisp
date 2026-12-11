;;;; Task: primes - Sieve of Eratosthenes up to N.
;;;;
;;;; Approach: a specialised (unsigned-byte 8) vector of N+1 flags, 1 = prime. Multiples of each
;;;; prime i are cleared from i*i with a step of i; a final pass sums, counts and finds the
;;;; largest prime.
;;;;
;;;; Common Lisp notes: the type declarations let SBCL open-code the array accesses and keep
;;;; all arithmetic in unboxed fixnums (the default-size sum, ~1.2e13, is still a fixnum on a
;;;; 64-bit SBCL). (safety 1) keeps bounds checks; see hello.lisp for how the file serves both
;;;; the script and the saved-image variants.

(declaim (optimize (speed 3) (safety 1)))

(defun sieve (n)
  "Return the flags vector for 0..N: element I is 1 when I is prime."
  (declare (type (integer 0 #.(expt 2 40)) n))
  (let ((flags (make-array (1+ n) :element-type '(unsigned-byte 8) :initial-element 1)))
    (setf (aref flags 0) 0)
    (when (>= n 1) (setf (aref flags 1) 0))
    (loop for i of-type fixnum from 2
          while (<= (* i i) n)
          when (= (aref flags i) 1)
            do (loop for j of-type fixnum from (* i i) to n by i
                     do (setf (aref flags j) 0)))
    flags))

(defun main ()
  (let* ((n (parse-integer (second sb-ext:*posix-argv*)))
         (flags (sieve n))
         (prime-count 0) (prime-sum 0) (largest 0))
    (declare (type fixnum prime-count prime-sum largest)
             (type (simple-array (unsigned-byte 8) (*)) flags))
    (loop for p of-type fixnum from 0 below (length flags)
          when (= (aref flags p) 1)
            do (incf prime-count) (incf prime-sum p) (setf largest p))
    (format t "count=~D~%sum=~D~%last=~D~%" prime-count prime-sum largest)
    (finish-output)))

#-bench-image (main)
