;;;; Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
;;;;
;;;; Approach: SB-EXT:MAP-DIRECTORY walks each tree recursively (as in fswalk); every regular file
;;;; is recorded under its relative path with "/" separators. Each file is read in 64 KiB chunks
;;;; and hashed with a HAND-WRITTEN SHA-256 (FIPS 180-4): 64-byte blocks, the message schedule in
;;;; a (UNSIGNED-BYTE 32) array, 32-bit additions and rotations masked with LOGAND (SBCL compiles
;;;; these as plain machine arithmetic). The union of both path sets is sorted with STRING<, which
;;;; compares code points and so matches the spec's UTF-8 byte order. COPY files are copied in
;;;; 64 KiB chunks to output-dir/<path>; ENSURE-DIRECTORIES-EXIST creates the folders.
;;;;
;;;; Common Lisp notes: neither ANSI CL nor SBCL's contribs have SHA-256 (SB-MD5 is the only
;;;; digest contrib), so it is written here and counts toward code size. Paths are handled as
;;;; native namestrings (SB-EXT:NATIVE-NAMESTRING / PARSE-NATIVE-NAMESTRING), so names with
;;;; several dots, a leading dot or wildcard-like characters are used verbatim; SBCL's file
;;;; functions use the wide Win32 APIs, so non-ASCII names work on Windows. Standard output is
;;;; UTF-8 (SBCL's default external format). See hello.lisp for the script/image dual use.

(declaim (optimize (speed 3) (safety 1)))

(defconstant +chunk+ 65536)

(declaim (type (simple-array (unsigned-byte 32) (64)) *k*))
(defparameter *k*
  (make-array 64 :element-type '(unsigned-byte 32) :initial-contents
              '(#x428a2f98 #x71374491 #xb5c0fbcf #xe9b5dba5 #x3956c25b #x59f111f1 #x923f82a4 #xab1c5ed5
                #xd807aa98 #x12835b01 #x243185be #x550c7dc3 #x72be5d74 #x80deb1fe #x9bdc06a7 #xc19bf174
                #xe49b69c1 #xefbe4786 #x0fc19dc6 #x240ca1cc #x2de92c6f #x4a7484aa #x5cb0a9dc #x76f988da
                #x983e5152 #xa831c66d #xb00327c8 #xbf597fc7 #xc6e00bf3 #xd5a79147 #x06ca6351 #x14292967
                #x27b70a85 #x2e1b2138 #x4d2c6dfc #x53380d13 #x650a7354 #x766a0abb #x81c2c92e #x92722c85
                #xa2bfe8a1 #xa81a664b #xc24b8b70 #xc76c51a3 #xd192e819 #xd6990624 #xf40e3585 #x106aa070
                #x19a4c116 #x1e376c08 #x2748774c #x34b0bcb5 #x391c0cb3 #x4ed8aa4a #x5b9cca4f #x682e6ff3
                #x748f82ee #x78a5636f #x84c87814 #x8cc70208 #x90befffa #xa4506ceb #xbef9a3f7 #xc67178f2)))

(deftype u32 () '(unsigned-byte 32))
(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(declaim (inline rotr add32))
(defun rotr (x n)
  (declare (type u32 x) (type (integer 1 31) n))
  (logior (ash x (- n)) (logand (ash x (- 32 n)) #xFFFFFFFF)))
(defun add32 (a b) (declare (type u32 a b)) (logand (+ a b) #xFFFFFFFF))

(defun sha256-blocks (h w data start end)
  "Run the SHA-256 compression function over the 64-byte blocks of DATA[START, END)."
  (declare (type (simple-array (unsigned-byte 32) (8)) h)
           (type (simple-array (unsigned-byte 32) (64)) w)
           (type octets data) (type fixnum start end))
  (let ((k *k*))
    (loop for base of-type fixnum from start below end by 64
          do (dotimes (i 16)
               (let ((p (+ base (* 4 i))))
                 (setf (aref w i) (logior (ash (aref data p) 24) (ash (aref data (+ p 1)) 16)
                                          (ash (aref data (+ p 2)) 8) (aref data (+ p 3))))))
             (loop for i from 16 below 64
                   do (let* ((w15 (aref w (- i 15))) (w2 (aref w (- i 2)))
                             (s0 (logxor (rotr w15 7) (rotr w15 18) (ash w15 -3)))
                             (s1 (logxor (rotr w2 17) (rotr w2 19) (ash w2 -10))))
                        (setf (aref w i) (logand (+ (aref w (- i 16)) s0 (aref w (- i 7)) s1) #xFFFFFFFF))))
             (let ((a (aref h 0)) (b (aref h 1)) (c (aref h 2)) (d (aref h 3))
                   (e (aref h 4)) (f (aref h 5)) (g (aref h 6)) (hh (aref h 7)))
               (declare (type u32 a b c d e f g hh))
               (dotimes (i 64)
                 (let* ((s1 (logxor (rotr e 6) (rotr e 11) (rotr e 25)))
                        (ch (logxor (logand e f) (logand (logxor e #xFFFFFFFF) g)))
                        (t1 (logand (+ hh s1 ch (aref k i) (aref w i)) #xFFFFFFFF))
                        (s0 (logxor (rotr a 2) (rotr a 13) (rotr a 22)))
                        (maj (logxor (logand a b) (logand a c) (logand b c)))
                        (t2 (logand (+ s0 maj) #xFFFFFFFF)))
                   (setf hh g g f f e
                         e (logand (+ d t1) #xFFFFFFFF)
                         d c c b b a
                         a (logand (+ t1 t2) #xFFFFFFFF))))
               (setf (aref h 0) (add32 (aref h 0) a) (aref h 1) (add32 (aref h 1) b)
                     (aref h 2) (add32 (aref h 2) c) (aref h 3) (add32 (aref h 3) d)
                     (aref h 4) (add32 (aref h 4) e) (aref h 5) (add32 (aref h 5) f)
                     (aref h 6) (add32 (aref h 6) g) (aref h 7) (add32 (aref h 7) hh))))))

(defun sha256-file (pathname)
  "The SHA-256 of a file as 64 lower-case hex digits, and the file's size in bytes."
  (let ((h (make-array 8 :element-type '(unsigned-byte 32)
                         :initial-contents '(#x6a09e667 #xbb67ae85 #x3c6ef372 #xa54ff53a
                                             #x510e527f #x9b05688c #x1f83d9ab #x5be0cd19)))
        (w (make-array 64 :element-type '(unsigned-byte 32)))
        (buf (make-array (+ +chunk+ 128) :element-type '(unsigned-byte 8)))
        (have 0)                                     ; bytes waiting in BUF (< 64 after hashing)
        (total 0))
    (declare (type fixnum have total))
    (with-open-file (in pathname :element-type '(unsigned-byte 8))
      (loop for end of-type fixnum = (read-sequence buf in :start have :end (+ have +chunk+))
            while (> end have)
            do (incf total (- end have))
               (let ((whole (* 64 (floor end 64))))
                 (sha256-blocks h w buf 0 whole)
                 (replace buf buf :start2 whole :end2 end)
                 (setf have (- end whole)))))
    ;; padding: 0x80, zeros, the bit length as a 64-bit big-endian integer
    (setf (aref buf have) #x80)
    (let ((end (* 64 (ceiling (+ have 9) 64))))
      (fill buf 0 :start (1+ have) :end end)
      (let ((bits (* 8 total)))
        (dotimes (i 8)
          (setf (aref buf (- end 1 i)) (ldb (byte 8 (* 8 i)) bits))))
      (sha256-blocks h w buf 0 end))
    (values (format nil "~(~{~8,'0X~}~)" (coerce h 'list)) total)))

(defun entry-name (pathname)
  "The last component of PATHNAME's native namestring (without a trailing separator)."
  (let* ((native (sb-ext:native-namestring pathname))
         (end (if (and (plusp (length native)) (find (char native (1- (length native))) "/\\"))
                  (1- (length native))
                  (length native)))
         (slash (position-if (lambda (c) (find c "/\\")) native :end end :from-end t)))
    (subseq native (if slash (1+ slash) 0) end)))

(defun native-dir (path)
  (sb-ext:parse-native-namestring path nil *default-pathname-defaults* :as-directory t))

(defun scan (root)
  "EQUAL hash table: relative path (\"/\"-separated) -> (sha256 size . pathname)."
  (let ((files (make-hash-table :test 'equal)))
    (labels ((walk (dir rel)
               (sb-ext:map-directory
                (lambda (entry)
                  (let* ((name (entry-name entry))
                         (child (if (string= rel "") name (concatenate 'string rel "/" name))))
                    (if (and (null (pathname-name entry)) (null (pathname-type entry)))
                        (walk entry child)
                        (multiple-value-bind (hash size) (sha256-file entry)
                          (setf (gethash child files) (list* hash size entry))))))
                dir :files t :directories t :classify-symlinks nil)))
      (walk (native-dir root) ""))
    files))

(defun copy-file (from to)
  (ensure-directories-exist to)
  (let ((buf (make-array +chunk+ :element-type '(unsigned-byte 8))))
    (with-open-file (in from :element-type '(unsigned-byte 8))
      (with-open-file (out to :element-type '(unsigned-byte 8) :direction :output
                              :if-exists :supersede)
        (loop for n = (read-sequence buf in)
              while (plusp n)
              do (write-sequence buf out :end n))))))

(defun main ()
  (destructuring-bind (src-root dst-root out-root) (subseq (rest sb-ext:*posix-argv*) 0 3)
    (let* ((src (scan src-root))
           (dst (scan dst-root))
           (paths (let ((all (make-hash-table :test 'equal)))
                    (loop for p being the hash-keys of src do (setf (gethash p all) t))
                    (loop for p being the hash-keys of dst do (setf (gethash p all) t))
                    (sort (loop for p being the hash-keys of all collect p) #'string<)))
           (copy 0) (delete 0) (same 0) (copied-bytes 0)
           (plan '()))
      (ensure-directories-exist (native-dir out-root))   ; exists even if nothing is copied
      (dolist (rel paths)
        (let ((s (gethash rel src))
              (d (gethash rel dst)))
          (cond ((null s)
                 (push (format nil "DELETE~C~A~C~A" #\Tab rel #\Tab (first d)) plan)
                 (incf delete))
                ((and d (string= (first d) (first s)))
                 (push (format nil "SAME~C~A~C~A" #\Tab rel #\Tab (first s)) plan)
                 (incf same))
                (t
                 (push (format nil "COPY~C~A~C~A" #\Tab rel #\Tab (first s)) plan)
                 (incf copy)
                 (incf copied-bytes (second s))
                 (copy-file (cddr s) (sb-ext:parse-native-namestring
                                      (concatenate 'string out-root "/" rel)))))))
      (format t "src_files=~D~%dst_files=~D~%copy=~D~%delete=~D~%same=~D~%copied_bytes=~D~%"
              (hash-table-count src) (hash-table-count dst) copy delete same copied-bytes)
      (dolist (line (nreverse plan))
        (write-line line))
      (finish-output))))

#-bench-image (main)
