;;;; Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
;;;;
;;;; Approach: both files are opened with :ELEMENT-TYPE (UNSIGNED-BYTE 8); READ-SEQUENCE fills
;;;; a 65536-byte buffer, the CRC is updated byte by byte from a 256-entry table, and
;;;; WRITE-SEQUENCE writes the same bytes out. The CRC is computed by hand as the spec requires.
;;;;
;;;; Common Lisp notes: the table is a (simple-array (unsigned-byte 32) (256)) and the CRC is
;;;; declared (unsigned-byte 32), so SBCL does the XORs and shifts on raw machine words without
;;;; bignums. See hello.lisp for the script/image dual use of this file.

(declaim (optimize (speed 3) (safety 1)))

(defconstant +chunk+ 65536)

(defun make-crc-table ()
  (let ((table (make-array 256 :element-type '(unsigned-byte 32))))
    (dotimes (n 256 table)
      (let ((c n))
        (declare (type (unsigned-byte 32) c))
        (dotimes (k 8)
          (setf c (if (logbitp 0 c)
                      (logxor #xEDB88320 (ash c -1))
                      (ash c -1))))
        (setf (aref table n) c)))))

(defun update-crc (crc table buffer end)
  "Feed bytes 0..END-1 of BUFFER into CRC and return the new CRC."
  (declare (type (unsigned-byte 32) crc)
           (type (simple-array (unsigned-byte 32) (256)) table)
           (type (simple-array (unsigned-byte 8) (*)) buffer)
           (type fixnum end))
  (dotimes (i end crc)
    (setf crc (logxor (aref table (logand (logxor crc (aref buffer i)) #xFF))
                      (ash crc -8)))))

(defun main ()
  (destructuring-bind (src dst) (rest sb-ext:*posix-argv*)
    (let ((table (make-crc-table))
          (buffer (make-array +chunk+ :element-type '(unsigned-byte 8)))
          (crc #xFFFFFFFF)
          (total 0))
      (declare (type (unsigned-byte 32) crc) (type fixnum total))
      (with-open-file (in src :element-type '(unsigned-byte 8))
        (with-open-file (out dst :element-type '(unsigned-byte 8)
                                 :direction :output :if-exists :supersede)
          (loop for end of-type fixnum = (read-sequence buffer in)
                while (plusp end)
                do (setf crc (update-crc crc table buffer end))
                   (write-sequence buffer out :end end)
                   (incf total end))))
      (setf crc (logxor crc #xFFFFFFFF))
      (format t "bytes=~D~%crc32=~(~8,'0X~)~%" total crc)
      (finish-output))))

#-bench-image (main)
