;;;; Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
;;;;
;;;; Approach: recursive SB-EXT:MAP-DIRECTORY calls. It hands each entry over as a pathname:
;;;; sub-folders in directory form (no name, no type), files in file form. With
;;;; :CLASSIFY-SYMLINKS NIL a symbolic link is reported as a file and never followed (the tree
;;;; has none). The entry's name is the last component of its native namestring, so names
;;;; with several dots or a leading dot are taken verbatim. A file's size is FILE-LENGTH of the
;;;; file opened as bytes. Per-extension totals live in an EQUAL hash table.
;;;;
;;;; Common Lisp notes: ANSI DIRECTORY works on wild pathnames and resolves symlinks (TRUENAME),
;;;; and ANSI CL has no "file size without opening" function, hence SBCL's MAP-DIRECTORY (in
;;;; SB-EXT, part of SBCL itself) plus OPEN/FILE-LENGTH. SB-POSIX:STAT was not used: on Windows
;;;; it goes through the narrow (ANSI code page) CRT functions and fails on names such as
;;;; 資料_40, while SBCL's own file functions use the wide Win32 APIs. See hello.lisp for the
;;;; script/image dual use of this file.

(declaim (optimize (speed 1) (safety 1)))

(defun entry-name (pathname)
  "The last component of PATHNAME's native namestring (without a trailing separator)."
  (let* ((native (sb-ext:native-namestring pathname))
         (end (if (and (plusp (length native)) (find (char native (1- (length native))) "/\\"))
                  (1- (length native))
                  (length native)))
         (slash (position-if (lambda (c) (find c "/\\")) native :end end :from-end t)))
    (subseq native (if slash (1+ slash) 0) end)))

(defun extension (name)
  (let ((dot (position #\. name :from-end t)))
    (if (or (null dot) (zerop dot) (= dot (1- (length name))))
        "(none)"
        (string-downcase (subseq name (1+ dot))))))

(defun file-size (pathname)
  (with-open-file (in pathname :element-type '(unsigned-byte 8))
    (file-length in)))

(defun main ()
  (let ((root (sb-ext:parse-native-namestring (second sb-ext:*posix-argv*) nil
                                              *default-pathname-defaults* :as-directory t))
        (dirs 0) (files 0) (total 0) (empty 0) (non-ascii 0) (max-depth 0)
        (largest "") (largest-size -1)
        (by-ext (make-hash-table :test 'equal)))    ; extension -> (count . bytes)
    (labels ((walk (dir rel depth)
               (let ((has-entries nil))
                 (sb-ext:map-directory
                  (lambda (entry)
                    (let* ((name (entry-name entry))
                           (child-rel (if (string= rel "") name (concatenate 'string rel "/" name)))
                           (d (1+ depth)))
                      (setf has-entries t
                            max-depth (max max-depth d))
                      (when (find-if (lambda (c) (> (char-code c) 127)) name)
                        (incf non-ascii))
                      (if (and (null (pathname-name entry)) (null (pathname-type entry)))
                          (progn (incf dirs)
                                 (walk entry child-rel d))
                          (let ((size (file-size entry))
                                (agg (or (gethash (extension name) by-ext)
                                         (setf (gethash (extension name) by-ext) (cons 0 0)))))
                            (incf files)
                            (incf total size)
                            (incf (car agg))
                            (incf (cdr agg) size)
                            (when (> size largest-size)
                              (setf largest child-rel largest-size size))))))
                  dir :files t :directories t :classify-symlinks nil)
                 (when (and (not has-entries) (plusp depth))
                   (incf empty)))))
      (walk root "" 0))
    (format t "dirs=~D~%files=~D~%bytes=~D~%empty_dirs=~D~%non_ascii=~D~%max_depth=~D~%largest=~A ~D~%"
            dirs files total empty non-ascii max-depth largest largest-size)
    (let ((exts '()))
      (maphash (lambda (ext agg) (push (list ext (car agg) (cdr agg)) exts)) by-ext)
      (setf exts (sort exts (lambda (a b) (or (> (third a) (third b))
                                              (and (= (third a) (third b)) (string< (first a) (first b)))))))
      (loop for (ext n bytes) in exts
            repeat 10
            do (format t "ext=~A ~D ~D~%" ext n bytes)))
    (finish-output)))

#-bench-image (main)
