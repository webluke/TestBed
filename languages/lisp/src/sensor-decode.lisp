;;;; Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
;;;;
;;;; Approach: the file is read with READ-SEQUENCE in 65,536-byte chunks into one
;;;; (UNSIGNED-BYTE 8) buffer; before each read the unscanned tail (less than one packet) is
;;;; moved to the front, so memory stays bounded and packets may straddle chunk boundaries. The
;;;; scan follows the spec's rule exactly: a byte other than 0xA5 is skipped (POSITION jumps to
;;;; the next sync byte); a 0xA5 byte starts a candidate that is truncated, has a bad header,
;;;; a bad CRC, or is valid and taken whole. A rejected candidate costs one byte. Skipped bytes
;;;; are counted and grouped into gaps.
;;;;
;;;; The CRC-16/CCITT-FALSE is hand-written and table-driven (a 256-entry (UNSIGNED-BYTE 16)
;;;; table). Payload fields are assembled from bytes (little-endian) and sign-extended by hand.
;;;; Statistics are fixnum min/max/sum; the mean is rounded half away from zero in integers.
;;;;
;;;; Common Lisp notes: (declaim (optimize (speed 3) (safety 1))) with fixnum and specialised
;;;; array declarations keeps the hot loop in unboxed machine integers. See hello.lisp for the
;;;; script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defconstant +chunk+ 65536)
(defconstant +sync+ #xA5)
(defconstant +max-packet+ 13)                       ; 3 + 8 + 2

(declaim (type (simple-array (unsigned-byte 16) (256)) *crc-table*))
(defparameter *crc-table*
  (let ((table (make-array 256 :element-type '(unsigned-byte 16))))
    (dotimes (n 256 table)
      (let ((c (ash n 8)))
        (dotimes (k 8)
          (setf c (if (logtest c #x8000) (logxor (ash c 1) #x1021) (ash c 1))))
        (setf (aref table n) (logand c #xFFFF))))))

(defun payload-length (type)
  (case type (1 2) (2 6) (3 8) (4 2) (t -1)))

(defstruct (stat (:constructor make-stat ()))
  (lo most-positive-fixnum :type fixnum)
  (hi most-negative-fixnum :type fixnum)
  (total 0 :type fixnum))

(declaim (inline stat-add))
(defun stat-add (s v)
  (declare (type stat s) (type fixnum v))
  (when (< v (stat-lo s)) (setf (stat-lo s) v))
  (when (> v (stat-hi s)) (setf (stat-hi s) v))
  (incf (stat-total s) v))

(defun stat-mean (s count)
  "Sum / COUNT rounded half away from zero."
  (let* ((total (stat-total s))
         (q (floor (+ (* 2 (abs total)) count) (* 2 count))))
    (if (minusp total) (- q) q)))

(defun fixed (v decimals)
  "V in units of 10^-DECIMALS as a decimal string: -5, 2 -> \"-0.05\"."
  (multiple-value-bind (whole frac) (floor (abs v) (expt 10 decimals))
    (format nil "~:[~;-~]~D.~v,'0D" (minusp v) whole decimals frac)))

(defun main ()
  (let ((buf (make-array (+ +chunk+ +max-packet+) :element-type '(unsigned-byte 8)))
        (len 0) (pos 0) (eof nil)
        (counts (make-array 5 :element-type 'fixnum :initial-element 0))
        (temp (make-stat)) (battery (make-stat))
        (accel (vector (make-stat) (make-stat) (make-stat)))
        (gps (vector (make-stat) (make-stat)))
        (total-bytes 0) (bad-header 0) (bad-crc 0) (truncated 0) (gaps 0) (skipped 0)
        (in-gap nil)
        (table *crc-table*))
    (declare (type (simple-array (unsigned-byte 8) (*)) buf)
             (type fixnum len pos total-bytes bad-header bad-crc truncated gaps skipped))
    (labels ((u8 (i) (aref buf i))
             (u16 (i) (logior (aref buf i) (ash (aref buf (1+ i)) 8)))
             (s16 (i) (let ((v (u16 i))) (if (>= v #x8000) (- v #x10000) v)))
             (s32 (i) (let ((v (logior (u16 i) (ash (u16 (+ i 2)) 16))))
                        (if (>= v #x80000000) (- v #x100000000) v)))
             (crc16 (start end)
               (declare (type fixnum start end))
               (let ((crc #xFFFF))
                 (declare (type (unsigned-byte 16) crc))
                 (loop for i of-type fixnum from start below end
                       do (setf crc (logxor (logand (ash crc 8) #xFFFF)
                                            (aref table (logxor (ash crc -8) (aref buf i))))))
                 crc))
             (skip (n)
               (declare (type fixnum n))
               (unless in-gap
                 (incf gaps)
                 (setf in-gap t))
               (incf skipped n)
               (incf pos n)))
      (declare (inline u8 u16 s16 s32 crc16))
      (with-open-file (in (second sb-ext:*posix-argv*) :element-type '(unsigned-byte 8))
        (loop
          ;; keep at least one whole packet of look-ahead unless the file has ended
          (when (and (not eof) (< (- len pos) +max-packet+))
            (replace buf buf :start2 pos :end2 len)
            (setf len (- len pos) pos 0)
            (let ((end (read-sequence buf in :start len :end (+ len +chunk+))))
              (declare (type fixnum end))
              (if (> end len)
                  (progn (incf total-bytes (- end len))
                         (setf len end))
                  (setf eof t))))
          (when (>= pos len) (return))
          (if (/= (u8 pos) +sync+)
              (skip (- (or (position +sync+ buf :start pos :end len) len) pos))
              ;; a candidate packet at POS
              (let* ((avail (- len pos))
                     (type (if (>= avail 3) (u8 (+ pos 1)) 0))
                     (plen (if (>= avail 3) (payload-length type) -1)))
                (declare (type fixnum avail type plen))
                (cond ((< avail 3) (incf truncated) (skip 1))
                      ((/= plen (u8 (+ pos 2))) (incf bad-header) (skip 1))
                      ((< avail (+ 3 plen 2)) (incf truncated) (skip 1))
                      ((/= (crc16 (+ pos 1) (+ pos 3 plen))
                           (logior (ash (u8 (+ pos 3 plen)) 8) (u8 (+ pos 4 plen))))
                       (incf bad-crc) (skip 1))
                      (t
                       (let ((p (+ pos 3)))
                         (incf (aref counts type))
                         (case type
                           (1 (stat-add temp (s16 p)))
                           (2 (stat-add (svref accel 0) (s16 p))
                              (stat-add (svref accel 1) (s16 (+ p 2)))
                              (stat-add (svref accel 2) (s16 (+ p 4))))
                           (3 (stat-add (svref gps 0) (s32 p))
                              (stat-add (svref gps 1) (s32 (+ p 4))))
                           (4 (stat-add battery (u16 p)))))
                       (incf pos (+ 3 plen 2))
                       (setf in-gap nil))))))))
    (flet ((triple (s n conv)
             (format nil "~A/~A/~A" (funcall conv (stat-lo s)) (funcall conv (stat-hi s))
                     (funcall conv (stat-mean s n)))))
      (format t "bytes=~D~%packets=~D~%" total-bytes (reduce #'+ counts))
      (let ((n (aref counts 1)))
        (format t "temperature count=~D~:[~; min=~A max=~A mean=~A~]~%" n (plusp n)
                (and (plusp n) (fixed (stat-lo temp) 2)) (and (plusp n) (fixed (stat-hi temp) 2))
                (and (plusp n) (fixed (stat-mean temp n) 2))))
      (let ((n (aref counts 2)))
        (format t "accel count=~D" n)
        (when (plusp n)
          (loop for axis in '("x" "y" "z")
                for s across accel
                do (format t " ~A=~A" axis (triple s n #'princ-to-string))))
        (terpri))
      (let ((n (aref counts 3)))
        (format t "gps count=~D" n)
        (when (plusp n)
          (loop for name in '("lat" "lon")
                for s across gps
                do (format t " ~A=~A" name (triple s n (lambda (v) (fixed v 7))))))
        (terpri))
      (let ((n (aref counts 4)))
        (format t "battery count=~D~:[~; min=~D max=~D mean=~D~]~%" n (plusp n)
                (stat-lo battery) (stat-hi battery) (and (plusp n) (stat-mean battery n))))
      (format t "bad_header=~D~%bad_crc=~D~%truncated=~D~%gaps=~D~%skipped_bytes=~D~%"
              bad-header bad-crc truncated gaps skipped))
    (finish-output)))

#-bench-image (main)
