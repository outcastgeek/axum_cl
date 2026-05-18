;;;; repl.lisp
;;;; Load this file from SLY with C-c C-l to start a project REPL.

(require :asdf)

(in-package #:cl-user)

(defvar *http-lisp-example-repl-mode* nil)

(defparameter *http-lisp-repl-project-root*
  (make-pathname :name nil
                 :type nil
                 :defaults (or *load-truename*
                               *compile-file-truename*
                               *default-pathname-defaults*)))

(defun http-lisp-repl-shared-library-name ()
  #+darwin "libhttp_bridge.dylib"
  #+(and unix (not darwin)) "libhttp_bridge.so"
  #+windows "http_bridge.dll"
  #-(or darwin unix windows) "libhttp_bridge.so")

(defun http-lisp-repl-library-paths ()
  (let ((name (http-lisp-repl-shared-library-name)))
    (list (merge-pathnames (format nil "crates/target/debug/~A" name) *http-lisp-repl-project-root*)
          (merge-pathnames (format nil "lib/debug/~A" name) *http-lisp-repl-project-root*)
          (merge-pathnames (format nil "crates/target/release/~A" name) *http-lisp-repl-project-root*)
          (merge-pathnames (format nil "lib/release/~A" name) *http-lisp-repl-project-root*)
          (merge-pathnames name *http-lisp-repl-project-root*))))

(defun http-lisp-repl-library-path ()
  (some #'probe-file (http-lisp-repl-library-paths)))

(defun http-lisp-repl-maybe-load-quicklisp ()
  (let ((setup (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname))))
    (when (probe-file setup)
      (load setup))))

(defun http-lisp-repl-build-rust-bridge ()
  (format t "~&Building Rust HTTP bridge...~%")
  (uiop:run-program
   (list "cargo" "build"
         "--manifest-path" (namestring (merge-pathnames "crates/Cargo.toml" *http-lisp-repl-project-root*))
         "-p" "http_bridge")
   :output t
   :error-output t))

(defun http-lisp-repl-ensure-rust-bridge-built ()
  (unless (http-lisp-repl-library-path)
    (http-lisp-repl-build-rust-bridge))
  (or (http-lisp-repl-library-path)
      (error "Rust HTTP bridge build finished, but no shared library was found.")))

(defun http-lisp-repl-load-system ()
  (let* ((ql-package (find-package "QL"))
         (quickload (and ql-package
                          (find-symbol "QUICKLOAD" ql-package))))
    (when (and quickload (fboundp quickload))
      (funcall (symbol-function quickload) :axum_cl))
    (asdf:load-system :axum_cl :force t)))

(defun http-lisp-repl-call (name &rest args)
  (let* ((package (find-package "HTTP-LISP"))
         (symbol (and package (find-symbol name package))))
    (unless (and symbol (fboundp symbol))
      (error "Unable to find HTTP-LISP function ~A." name))
    (apply (symbol-function symbol) args)))

(defun http-lisp-repl-symbol (name &optional (package-name "HTTP-LISP"))
  (let* ((package (find-package package-name))
         (symbol (and package (find-symbol name package))))
    (unless symbol
      (error "Unable to find ~A symbol ~A." package-name name))
    symbol))

(defun http-lisp-repl-abi-mismatch-p (condition)
  (let ((symbol (and (find-package "HTTP-LISP")
                     (find-symbol "HTTP-ABI-MISMATCH" "HTTP-LISP"))))
    (and symbol (typep condition symbol))))

(defun http-lisp-repl-check-abi ()
  (handler-case
      (values t (http-lisp-repl-call "CHECK-HTTP-ABI"))
    (condition (condition)
      (if (http-lisp-repl-abi-mismatch-p condition)
          (values nil condition)
          (error condition)))))

(defun http-lisp-repl-stop-current-example-if-loaded ()
  (let* ((package (find-package "HTTP-LISP-EXAMPLES"))
         (symbol (and package (find-symbol "STOP-CURRENT-EXAMPLE" package))))
    (when (and symbol (fboundp symbol))
      (funcall (symbol-function symbol)))))

(defun http-lisp-repl-close-foreign-library (library)
  (let* ((package (find-package "CFFI"))
         (symbol (and package (find-symbol "CLOSE-FOREIGN-LIBRARY" package))))
    (when (and symbol (fboundp symbol))
      (funcall (symbol-function symbol) library))))

(defun http-lisp-repl-loaded-library ()
  (let ((symbol (http-lisp-repl-symbol "*HTTP-LIBRARY*")))
    (and (boundp symbol) (symbol-value symbol))))

(defun http-lisp-repl-close-loaded-library ()
  (let ((symbol (http-lisp-repl-symbol "*HTTP-LIBRARY*")))
    (when (and (boundp symbol) (symbol-value symbol))
      (ignore-errors (http-lisp-repl-close-foreign-library (symbol-value symbol)))
      (setf (symbol-value symbol) nil))))

(defun http-lisp-repl-load-library-and-check (path)
  (http-lisp-repl-call "LOAD-HTTP-LIBRARY" :path path :check-abi nil)
  (http-lisp-repl-check-abi))

(defun http-lisp-repl-load-compatible-library ()
  (let ((path (http-lisp-repl-ensure-rust-bridge-built)))
    (multiple-value-bind (ok condition)
        (if (http-lisp-repl-loaded-library)
            (http-lisp-repl-check-abi)
            (http-lisp-repl-load-library-and-check path))
      (unless ok
        (format t "~&Rust HTTP bridge ABI mismatch: ~A~%" condition)
        (format t "~&Rebuilding Rust HTTP bridge and reloading the shared library...~%")
        (http-lisp-repl-stop-current-example-if-loaded)
        (http-lisp-repl-close-loaded-library)
        (http-lisp-repl-build-rust-bridge)
        (setf path (http-lisp-repl-ensure-rust-bridge-built))
        (http-lisp-repl-load-system)
        (http-lisp-repl-call "LOAD-HTTP-LIBRARY" :path path :check-abi nil)
        (multiple-value-bind (rebuilt-ok rebuilt-condition) (http-lisp-repl-check-abi)
          (unless rebuilt-ok
            (format t "~&Rust HTTP bridge ABI is still mismatched after rebuild: ~A~%" rebuilt-condition)
            (format t "~&The old dylib is still mapped in this Lisp image. Restart SLY/SBCL, then load repl.lisp again.~%")
            (return-from http-lisp-repl-load-compatible-library :restart-required)))))
    path))

(defun http-lisp-repl-start ()
  (setf cl-user::*http-lisp-example-repl-mode* t)
  (http-lisp-repl-maybe-load-quicklisp)
  (pushnew *http-lisp-repl-project-root* asdf:*central-registry* :test #'equal)
  (http-lisp-repl-load-system)
  (let ((library-state (http-lisp-repl-load-compatible-library)))
    (setf *package* (find-package "HTTP-LISP"))
    (if (eq library-state :restart-required)
        (progn
          (format t "~&Loaded axum_cl Lisp code, but the Rust bridge requires a fresh Lisp process.~%")
          :restart-required)
        (progn
          (format t "~&Loaded axum_cl. Current package: ~A~%" *package*)
          :ready))))

(http-lisp-repl-start)

;; sbcl --noinform --non-interactive --load "repl.lisp"
