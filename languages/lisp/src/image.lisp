;;;; Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
;;;;
;;;; Approach: the whole PPM is read into an octet vector and the header is parsed by hand.
;;;; Grayscale uses g = (299R + 587G + 114B) / 1000 with FLOOR. The blur is separable: a
;;;; horizontal 3-tap sum per row (edge pixels repeated), then a vertical 3-tap sum of those
;;;; with clamped rows, divided by 9 - identical to summing the 9 neighbours directly.
;;;; The PGM header and pixels are written to a binary stream.
;;;;
;;;; Common Lisp notes: all images are flat specialised vectors indexed y*w+x ((unsigned-byte 8)
;;;; for pixels, FIXNUM for the row sums), so SBCL compiles the loops to plain machine code.
;;;; See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defun read-file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((data (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence data in)
      data)))

(defun whitespacep (b)
  (member b '(9 10 13 32)))

(defun parse-ppm (data)
  "Return (values width height pixel-offset) for a binary PPM in DATA."
  (declare (type octets data))
  (let ((pos 0) (fields '()))
    (declare (type fixnum pos))
    ;; four whitespace-separated header fields: magic, width, height, maxval
    (dotimes (k 4)
      (loop while (whitespacep (aref data pos)) do (incf pos))
      (let ((start pos))
        (loop until (whitespacep (aref data pos)) do (incf pos))
        (push (map 'string #'code-char (subseq data start pos)) fields)))
    (setf fields (nreverse fields))
    (unless (string= (first fields) "P6")
      (error "not a binary PPM"))
    ;; exactly one whitespace byte separates maxval from the pixels
    (values (parse-integer (second fields)) (parse-integer (third fields)) (1+ pos))))

(defun grayscale (data offset count)
  (declare (type octets data) (type fixnum offset count))
  (let ((gray (make-array count :element-type '(unsigned-byte 8))))
    (dotimes (i count gray)
      (let ((p (+ offset (* 3 i))))
        (declare (type fixnum p))
        (setf (aref gray i)
              (floor (+ (* 299 (aref data p))
                        (* 587 (aref data (+ p 1)))
                        (* 114 (aref data (+ p 2))))
                     1000))))))

(defun blur (gray w h)
  (declare (type octets gray) (type (integer 1 100000) w h))
  (let ((hsum (make-array (* w h) :element-type 'fixnum))
        (out (make-array (* w h) :element-type '(unsigned-byte 8))))
    ;; horizontal pass: hsum[x] = g[x-1] + g[x] + g[x+1] with clamped x
    (dotimes (y h)
      (let ((row (* y w)))
        (declare (type fixnum row))
        (dotimes (x w)
          (setf (aref hsum (+ row x))
                (+ (aref gray (+ row (max (1- x) 0)))
                   (aref gray (+ row x))
                   (aref gray (+ row (min (1+ x) (1- w)))))))))
    ;; vertical pass over the row sums with clamped y, then / 9
    (dotimes (y h out)
      (let ((up (* w (max (1- y) 0)))
            (mid (* w y))
            (down (* w (min (1+ y) (1- h)))))
        (declare (type fixnum up mid down))
        (dotimes (x w)
          (setf (aref out (+ mid x))
                (floor (+ (aref hsum (+ up x)) (aref hsum (+ mid x)) (aref hsum (+ down x)))
                       9)))))))

(defun write-pgm (path out w h)
  (with-open-file (s path :element-type '(unsigned-byte 8)
                          :direction :output :if-exists :supersede)
    (write-sequence (map '(vector (unsigned-byte 8)) #'char-code
                         (format nil "P5~C~D ~D~C255~C" #\Newline w h #\Newline #\Newline))
                    s)
    (write-sequence out s)))

(defun main ()
  (destructuring-bind (in-path out-path) (rest sb-ext:*posix-argv*)
    (let ((data (read-file-octets in-path)))
      (multiple-value-bind (w h offset) (parse-ppm data)
        (let ((out (blur (grayscale data offset (* w h)) w h))
              (sum 0)
              (weighted 0))
          (declare (type octets out) (type fixnum sum weighted))
          (write-pgm out-path out w h)
          (dotimes (i (length out))
            (let ((v (aref out i)))
              (incf sum v)
              (incf weighted (* v (1+ (mod i 251))))))
          (format t "width=~D~%height=~D~%sum=~D~%weighted=~D~%" w h sum weighted)
          (finish-output))))))

#-bench-image (main)
