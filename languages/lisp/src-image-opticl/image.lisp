;;;; Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
;;;;
;;;; Third-party variant "image-opticl": opticl (Quicklisp 2026-11-29) decodes the PPM
;;;; (OPTICL:READ-PNM-FILE gives an 8-bit RGB image, a (height width 3) array of octets; its
;;;; reader takes exactly one whitespace byte after maxval, as the spec says). The pixels are used
;;;; in place through the array's row-major storage vector (SB-EXT:ARRAY-STORAGE-VECTOR), which is
;;;; the R G B byte order of the file. Grayscale, the blur and the PGM are the stdlib row's code:
;;;; opticl's own conversions round differently, and its PNM writer puts width and height on
;;;; separate lines, so the header is written by hand. Grayscale uses g = (299R + 587G + 114B) /
;;;; 1000 with FLOOR; the blur is separable (a horizontal 3-tap sum per row with edge pixels
;;;; repeated, then a vertical 3-tap sum with clamped rows, divided by 9).
;;;;
;;;; Built into an executable image like the sbcl-image row: languages/lisp/third-party/env.lisp
;;;; loads the project-local Quicklisp first, so the QUICKLOAD below only loads compiled files.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (ql:quickload :opticl :silent t))

(declaim (optimize (speed 3) (safety 1)))

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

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
    (let ((img (opticl:read-pnm-file in-path)))
      (destructuring-bind (h w channels) (array-dimensions img)
        (unless (= channels 3) (error "not an RGB image"))
        (let ((out (blur (grayscale (sb-ext:array-storage-vector img) 0 (* w h)) w h))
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
