;;;; Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
;;;;
;;;; Approach: the whole file is read into an octet vector. The gzip header (RFC 1952) is parsed
;;;; by hand, then a hand-written inflater (RFC 1951) decodes stored, fixed-Huffman and
;;;; dynamic-Huffman blocks into one growable output vector (initially sized from the ISIZE
;;;; field of the trailer). Each Huffman code is decoded with one lookup table indexed by the
;;;; next max-length input bits (LSB first); an entry holds symbol * 16 + code length.
;;;; Back-references copy byte by byte, which handles overlapping matches. One final pass counts
;;;; the #x0A bytes and computes the CRC-32 (table-driven, as in fileio), which is checked
;;;; against the trailer together with the size.
;;;;
;;;; Common Lisp notes: ANSI CL has no compression support and SBCL ships no zlib/deflate contrib
;;;; (its internal core compression is not a public API), so inflate is written here. The bit
;;;; reader state lives in local variables of one function whose helpers are LABELS (local
;;;; calls, so SBCL keeps the state unboxed); octet and table vectors are specialised arrays.
;;;; See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(deftype octets () '(simple-array (unsigned-byte 8) (*)))
(deftype table () '(simple-array (unsigned-byte 32) (*)))

(defun u32-vector (&rest values)
  (make-array (length values) :element-type '(unsigned-byte 32) :initial-contents values))

(defparameter *length-base*
  (u32-vector 3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258))
(defparameter *length-extra*
  (u32-vector 0 0 0 0 0 0 0 0 1 1 1 1 2 2 2 2 3 3 3 3 4 4 4 4 5 5 5 5 0))
(defparameter *dist-base*
  (u32-vector 1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073
              4097 6145 8193 12289 16385 24577))
(defparameter *dist-extra*
  (u32-vector 0 0 0 0 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 10 10 11 11 12 12 13 13))
(defparameter *code-length-order* '(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15))

(defun build-huffman (lengths)
  "Canonical Huffman decoding table for the code LENGTHS (0 = unused symbol).
Returns (values table max-length)."
  (declare (type octets lengths))
  (let* ((max-len (max 1 (reduce #'max lengths)))
         (counts (make-array 16 :element-type 'fixnum :initial-element 0))
         (next (make-array 16 :element-type 'fixnum :initial-element 0))
         (table (make-array (ash 1 max-len) :element-type '(unsigned-byte 32) :initial-element 0)))
    (loop for l across lengths when (plusp l) do (incf (aref counts l)))
    ;; first code of each length (RFC 1951 section 3.2.2)
    (loop with code fixnum = 0
          for bits from 1 to 15
          do (setf code (ash (+ code (aref counts (1- bits))) 1)
                   (aref next bits) code))
    (loop for sym fixnum from 0
          for l of-type (unsigned-byte 8) across lengths
          when (plusp l)
            do (let ((code (aref next l))
                     (reversed 0))
                 (declare (type fixnum code reversed))
                 (incf (aref next l))
                 (dotimes (i l) (setf reversed (logior (ash reversed 1) (ldb (byte 1 i) code))))
                 (loop for k fixnum from reversed below (length table) by (ash 1 l)
                       do (setf (aref table k) (logior (ash sym 4) l)))))
    (values table max-len)))

(defun lengths-vector (spec)
  "SPEC is a list of (count length) pairs."
  (let ((v (make-array (loop for (n) in spec sum n) :element-type '(unsigned-byte 8))) (i 0))
    (loop for (n l) in spec do (fill v l :start i :end (+ i n)) (incf i n))
    v))

(defun inflate (in start capacity)
  "Inflate the deflate stream in IN from byte START. Returns (values output length end-position)."
  (declare (type octets in) (type fixnum start capacity))
  (let ((pos start)
        (bitbuf 0)
        (bitcount 0)
        (out (make-array (max capacity 1) :element-type '(unsigned-byte 8)))
        (outlen 0)
        (inlen (length in))
        (length-base *length-base*) (length-extra *length-extra*)
        (dist-base *dist-base*) (dist-extra *dist-extra*))
    (declare (type fixnum pos bitcount outlen inlen) (type (unsigned-byte 62) bitbuf)
             (type octets out) (type table length-base length-extra dist-base dist-extra))
    (labels ((need (n)
               (declare (type fixnum n))
               (loop while (< bitcount n)
                     do (setf bitbuf (logior bitbuf (ash (if (< pos inlen) (aref in pos) 0) bitcount)))
                        (incf pos)
                        (incf bitcount 8)))
             (bits (n)
               (declare (type (integer 0 16) n))
               (need n)
               (prog1 (logand bitbuf (1- (ash 1 n)))
                 (setf bitbuf (ash bitbuf (- n)))
                 (decf bitcount n)))
             (decode (table max-len)
               (declare (type table table) (type (integer 1 15) max-len))
               (need max-len)
               (let* ((entry (aref table (logand bitbuf (1- (ash 1 max-len)))))
                      (len (logand entry 15)))
                 (when (zerop len) (error "invalid Huffman code"))
                 (setf bitbuf (ash bitbuf (- len)))
                 (decf bitcount len)
                 (ash entry -4)))
             (reserve (extra)
               (declare (type fixnum extra))
               (when (> (+ outlen extra) (length out))
                 (let ((bigger (make-array (max (+ outlen extra) (* 2 (length out)))
                                           :element-type '(unsigned-byte 8))))
                   (replace bigger out :end2 outlen)
                   (setf out bigger))))
             (stored ()
               ;; drop the bits up to the byte boundary, give back whole buffered bytes
               (setf bitbuf (ash bitbuf (- (logand bitcount 7))))
               (decf bitcount (logand bitcount 7))
               (decf pos (floor bitcount 8))
               (setf bitbuf 0 bitcount 0)
               (when (> (+ pos 4) inlen) (error "truncated stored block"))
               (let ((len (logior (aref in pos) (ash (aref in (+ pos 1)) 8)))
                     (nlen (logior (aref in (+ pos 2)) (ash (aref in (+ pos 3)) 8))))
                 (unless (= len (logxor nlen #xFFFF)) (error "stored block length mismatch"))
                 (incf pos 4)
                 (when (> (+ pos len) inlen) (error "truncated stored block"))
                 (reserve len)
                 (replace out in :start1 outlen :start2 pos :end2 (+ pos len))
                 (incf outlen len)
                 (incf pos len)))
             (codes (lit lit-max dist dist-max)
               (loop
                 (let ((sym (decode lit lit-max)))
                   (declare (type fixnum sym))
                   (cond ((< sym 256)
                          (reserve 1)
                          (setf (aref out outlen) sym)
                          (incf outlen))
                         ((= sym 256) (return))
                         (t
                          (let ((li (- sym 257)))
                            (when (> li 28) (error "invalid length symbol"))
                            (let* ((len (+ (aref length-base li) (bits (aref length-extra li))))
                                   (dsym (decode dist dist-max)))
                              (when (> dsym 29) (error "invalid distance symbol"))
                              (let ((d (+ (aref dist-base dsym) (bits (aref dist-extra dsym)))))
                                (when (> d outlen) (error "distance too far back"))
                                (reserve len)
                                (loop for i fixnum from outlen below (+ outlen len)
                                      do (setf (aref out i) (aref out (- i d))))
                                (incf outlen len)))))))))
             (dynamic ()
               (let* ((hlit (+ (bits 5) 257))
                      (hdist (+ (bits 5) 1))
                      (hclen (+ (bits 4) 4))
                      (cl-lengths (make-array 19 :element-type '(unsigned-byte 8) :initial-element 0))
                      (lengths (make-array (+ hlit hdist) :element-type '(unsigned-byte 8)
                                                          :initial-element 0)))
                 (loop for k in *code-length-order*
                       repeat hclen
                       do (setf (aref cl-lengths k) (bits 3)))
                 (multiple-value-bind (cl-table cl-max) (build-huffman cl-lengths)
                   (let ((i 0))
                     (declare (type fixnum i))
                     (flet ((repeat-value (value count)
                              (when (> (+ i count) (length lengths)) (error "code lengths overrun"))
                              (fill lengths value :start i :end (+ i count))
                              (incf i count)))
                       (loop while (< i (length lengths))
                             do (let ((sym (decode cl-table cl-max)))
                                  (case sym
                                    (16 (when (zerop i) (error "repeat with no previous length"))
                                     (repeat-value (aref lengths (1- i)) (+ 3 (bits 2))))
                                    (17 (repeat-value 0 (+ 3 (bits 3))))
                                    (18 (repeat-value 0 (+ 11 (bits 7))))
                                    (t (setf (aref lengths i) sym) (incf i))))))))
                 (when (zerop (aref lengths 256)) (error "no end-of-block code"))
                 (multiple-value-bind (lit lit-max) (build-huffman (subseq lengths 0 hlit))
                   (multiple-value-bind (dist dist-max) (build-huffman (subseq lengths hlit))
                     (codes lit lit-max dist dist-max))))))
      (multiple-value-bind (fixed-lit fixed-lit-max)
          (build-huffman (lengths-vector '((144 8) (112 9) (24 7) (8 8))))
        (multiple-value-bind (fixed-dist fixed-dist-max) (build-huffman (lengths-vector '((30 5))))
          (loop
            (let ((final (bits 1)))
              (case (bits 2)
                (0 (stored))
                (1 (codes fixed-lit fixed-lit-max fixed-dist fixed-dist-max))
                (2 (dynamic))
                (t (error "invalid block type")))
              (when (= final 1) (return))))))
      (values out outlen (- pos (floor bitcount 8))))))

(defun make-crc-table ()
  (let ((table (make-array 256 :element-type '(unsigned-byte 32))))
    (dotimes (n 256 table)
      (let ((c n))
        (declare (type (unsigned-byte 32) c))
        (dotimes (k 8)
          (setf c (if (logbitp 0 c) (logxor #xEDB88320 (ash c -1)) (ash c -1))))
        (setf (aref table n) c)))))

(defun scan-output (out len)
  "Return (values newline-count crc32) of the first LEN bytes of OUT."
  (declare (type octets out) (type fixnum len))
  (let ((table (make-crc-table))
        (crc #xFFFFFFFF)
        (lines 0))
    (declare (type table table) (type (unsigned-byte 32) crc) (type fixnum lines))
    (dotimes (i len)
      (let ((b (aref out i)))
        (when (= b 10) (incf lines))
        (setf crc (logxor (aref table (logand (logxor crc b) #xFF)) (ash crc -8)))))
    (values lines (logxor crc #xFFFFFFFF))))

(defun read-file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((data (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence data in)
      data)))

(defun u32le (data i)
  (declare (type octets data) (type fixnum i))
  (logior (aref data i) (ash (aref data (+ i 1)) 8) (ash (aref data (+ i 2)) 16) (ash (aref data (+ i 3)) 24)))

(defun die (message)
  (format *error-output* "gunzip: ~A~%" message)
  (finish-output *error-output*)
  (sb-ext:exit :code 1 :abort t))

(defun main ()
  (let* ((gz (read-file-octets (second sb-ext:*posix-argv*)))
         (n (length gz)))
    (declare (type octets gz))
    (unless (and (>= n 18) (= (aref gz 0) #x1f) (= (aref gz 1) #x8b) (= (aref gz 2) 8))
      (die "not a gzip/deflate file"))
    (let ((flags (aref gz 3))
          (pos 10)
          (name ""))
      (when (logbitp 2 flags)                       ; FEXTRA
        (incf pos (+ 2 (aref gz pos) (ash (aref gz (1+ pos)) 8))))
      (when (logbitp 3 flags)                       ; FNAME: zero-terminated, Latin-1
        (let ((end (position 0 gz :start pos)))
          (setf name (map 'string #'code-char (subseq gz pos end))
                pos (1+ end))))
      (when (logbitp 4 flags)                       ; FCOMMENT
        (setf pos (1+ (position 0 gz :start pos))))
      (when (logbitp 1 flags)                       ; FHCRC
        (incf pos 2))
      (multiple-value-bind (out size trailer) (inflate gz pos (u32le gz (- n 4)))
        (when (> (+ trailer 8) n) (die "truncated trailer"))
        (multiple-value-bind (lines crc) (scan-output out size)
          (unless (and (= crc (u32le gz trailer))
                       (= (ldb (byte 32 0) size) (u32le gz (+ trailer 4))))
            (die "gzip trailer mismatch"))
          (format t "name=~A~%bytes=~D~%lines=~D~%crc32=~(~8,'0X~)~%" name size lines crc)
          (finish-output))))))

#-bench-image (main)
