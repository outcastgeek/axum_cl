;;;; Shared helpers for examples.

(require :asdf)

(let ((quicklisp-setup (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname))))
  (when (probe-file quicklisp-setup)
    (load quicklisp-setup)))

(defparameter cl-user::*http-lisp-examples-directory*
  (make-pathname :name nil
                 :type nil
                 :defaults (or *load-truename*
                               *compile-file-truename*
                               *default-pathname-defaults*)))

(defparameter cl-user::*http-lisp-project-directory*
  (merge-pathnames "../" cl-user::*http-lisp-examples-directory*))

(defparameter cl-user::*http-lisp-example-bridge-ready-p* nil)

(defun cl-user::http-lisp-example-build-rust-bridge ()
  (format t "~&Building Rust HTTP bridge...~%")
  (handler-case
      (progn
        (uiop:run-program
         (list "cargo" "build"
               "--manifest-path" (namestring (merge-pathnames "crates/Cargo.toml" cl-user::*http-lisp-project-directory*))
               "-p" "http_bridge")
         :output t
         :error-output t)
        t)
    (condition (condition)
      (format *error-output* "~&Unable to rebuild the Rust HTTP bridge from this Lisp image: ~A~%" condition)
      nil)))

(defun cl-user::http-lisp-example-symbol (name &optional (package-name "HTTP-LISP"))
  (let* ((package (find-package package-name))
         (symbol (and package (find-symbol name package))))
    (unless symbol
      (error "Unable to find ~A symbol ~A." package-name name))
    symbol))

(defun cl-user::http-lisp-example-abi-mismatch-p (condition)
  (let ((symbol (and (find-package "HTTP-LISP")
                     (find-symbol "HTTP-ABI-MISMATCH" "HTTP-LISP"))))
    (and symbol (typep condition symbol))))

(defun cl-user::http-lisp-example-close-foreign-library (library)
  (let* ((package (find-package "CFFI"))
         (symbol (and package (find-symbol "CLOSE-FOREIGN-LIBRARY" package))))
    (when (and symbol (fboundp symbol))
      (funcall (symbol-function symbol) library))))

(defun cl-user::http-lisp-example-close-loaded-library ()
  (let ((symbol (cl-user::http-lisp-example-symbol "*HTTP-LIBRARY*")))
    (when (and (boundp symbol) (symbol-value symbol))
      (ignore-errors (cl-user::http-lisp-example-close-foreign-library (symbol-value symbol)))
      (setf (symbol-value symbol) nil))))

(defun cl-user::http-lisp-example-load-bridge ()
  (let ((load-library (symbol-function (cl-user::http-lisp-example-symbol "LOAD-HTTP-LIBRARY")))
        (check-abi (symbol-function (cl-user::http-lisp-example-symbol "CHECK-HTTP-ABI"))))
    (handler-case
        (progn
          (funcall load-library)
          (funcall check-abi)
          t)
      (condition (condition)
        (if (cl-user::http-lisp-example-abi-mismatch-p condition)
            (progn
              (format t "~&Rust HTTP bridge ABI mismatch: ~A~%" condition)
              (cl-user::http-lisp-example-close-loaded-library)
              (if (cl-user::http-lisp-example-build-rust-bridge)
                  (handler-case
                      (progn
                        (funcall load-library)
                        (funcall check-abi)
                        t)
                    (condition (condition)
                      (format *error-output* "~&The Rust HTTP bridge is still not usable: ~A~%" condition)
                      (format *error-output* "~&Restart SLY/SBCL, load repl.lisp, then load the example again.~%")
                      nil))
                  (progn
                    (format *error-output* "~&Restart SLY/SBCL, load repl.lisp, then load the example again.~%")
                    nil)))
            (progn
              (format *error-output* "~&Unable to load the Rust HTTP bridge: ~A~%" condition)
              nil))))))

(pushnew cl-user::*http-lisp-project-directory* asdf:*central-registry* :test #'equal)
(asdf:load-system :axum_cl)
(setf cl-user::*http-lisp-example-bridge-ready-p* (cl-user::http-lisp-example-load-bridge))

(defpackage #:http-lisp-examples
  (:use #:cl #:http-lisp)
  (:export #:*example-server*
           #:stop-current-example))

(in-package #:http-lisp-examples)

(defparameter *examples-directory* cl-user::*http-lisp-examples-directory*)
(defparameter *project-directory* cl-user::*http-lisp-project-directory*)
(defparameter *examples-tmp-directory*
  (merge-pathnames "examples/tmp/" *project-directory*))

(defvar *example-server* nil)
(defvar *example-dispatch-thread* nil)
(defvar *example-dispatch-stop-fn* nil)
(defvar *example-dispatch-error-fn* nil)
(defvar *example-cleanup-fn* nil)

(defun example-bridge-ready-p ()
  cl-user::*http-lisp-example-bridge-ready-p*)

(defun example-bridge-not-ready ()
  (format *error-output* "~&Example not started because the Rust HTTP bridge is not loaded with a compatible ABI.~%")
  (format *error-output* "~&Restart SLY/SBCL, load repl.lisp, then load this example again.~%")
  nil)

(defun byte-vector-to-string (vector)
  (coerce (loop for octet across vector collect (code-char octet)) 'string))

(defun stream-string (stream-id &key (timeout-ms 5000))
  (with-output-to-string (out)
    (loop for chunk = (stream-wait stream-id :timeout-ms timeout-ms)
          do (cond
               ((null chunk) (error "Timed out waiting for stream ~A." stream-id))
               ((eq chunk :end) (return))
               ((eq chunk :cancelled) (return))
               ((typep chunk '(vector (unsigned-byte 8)))
                (write-string (byte-vector-to-string chunk) out))
               (t (error "Unexpected stream chunk ~S." chunk))))))

(defun body-string (body)
  (cond
    ((null body) "")
    ((stringp body) body)
    ((typep body '(vector (unsigned-byte 8))) (byte-vector-to-string body))
    ((http-lisp::stream-body-p body)
     (stream-string (http-lisp::stream-body-stream-id body)))
    (t (princ-to-string body))))

(defun response-body-string (response)
  (body-string (gethash :body response)))

(defun make-headers (&rest pairs)
  (let ((headers (make-hash-table :test 'equal)))
    (loop for (name value) on pairs by #'cddr
          do (setf (gethash (string-downcase (string name)) headers) value))
    headers))

(defun json-object (&rest pairs)
  (let ((object (make-hash-table :test 'equal)))
    (loop for (name value) on pairs by #'cddr
          do (setf (gethash name object) value))
    object))

(defun json-array (&rest values)
  (coerce values 'vector))

(defun response-with-content-type (content-type body &key (status 200) headers)
  (let ((response-headers (or headers (make-hash-table :test 'equal))))
    (setf (gethash "content-type" response-headers) content-type)
    (make-response :status status :headers response-headers :body body)))

(defun html-response (html &key (status 200) headers)
  (response-with-content-type "text/html; charset=utf-8" html :status status :headers headers))

(defun event-stream-response (body &key (status 200) headers)
  (let ((response-headers (or headers (make-hash-table :test 'equal))))
    (setf (gethash "cache-control" response-headers) "no-cache"
          (gethash "x-accel-buffering" response-headers) "no")
    (response-with-content-type "text/event-stream" body :status status :headers response-headers)))

(defun ensure-example-tls-files ()
  (let ((cert-env (uiop:getenv "HTTP_LISP_CERT"))
        (key-env (uiop:getenv "HTTP_LISP_KEY")))
    (cond
      ((and cert-env key-env)
       (values cert-env key-env))
      ((or cert-env key-env)
       (error "Set both HTTP_LISP_CERT and HTTP_LISP_KEY, or set neither to let the example generate a local development certificate."))
      (t
       (let ((cert-path (merge-pathnames "http-lisp-cert.pem" *examples-tmp-directory*))
             (key-path (merge-pathnames "http-lisp-key.pem" *examples-tmp-directory*)))
         (uiop:ensure-all-directories-exist (list *examples-tmp-directory*))
         (unless (and (probe-file cert-path) (probe-file key-path))
           (format t "~&Generating local development TLS certificate in examples/tmp/...~%")
           (uiop:run-program
            (list "openssl" "req" "-x509" "-newkey" "rsa:2048" "-nodes"
                  "-keyout" (namestring key-path)
                  "-out" (namestring cert-path)
                  "-days" "7"
                  "-subj" "/CN=localhost")
            :output :string
            :error-output :string))
         (values (namestring cert-path) (namestring key-path)))))))

(defun start-dispatch-loop (server &key (name "http-lisp-example-dispatcher"))
  (declare (ignore server name))
  (values nil (lambda () nil) (lambda () nil)))

(defun stop-dispatch-loop (thread stop-fn error-fn)
  (funcall stop-fn)
  (when thread
    (bt:join-thread thread))
  (let ((error (funcall error-fn)))
    (when error
      (error error))))

(defun example-env-enabled-p (name)
  (let ((value (uiop:getenv name)))
    (and value (not (string= value "")))))

(defun example-repl-mode-p ()
  (let ((flag (find-symbol "*HTTP-LISP-EXAMPLE-REPL-MODE*" "CL-USER")))
    (or (example-env-enabled-p "HTTP_LISP_EXAMPLE_REPL")
        (and flag (boundp flag) (symbol-value flag))
        (find-package "SLYNK")
        (find-package "SWANK"))))

(defun stop-current-example ()
  (when *example-server*
    (when *example-dispatch-stop-fn*
      (stop-dispatch-loop *example-dispatch-thread*
                          *example-dispatch-stop-fn*
                          *example-dispatch-error-fn*))
    (stop-server *example-server*)
    (free-server *example-server*)
    (when *example-cleanup-fn*
      (unwind-protect
           (funcall *example-cleanup-fn*)
        (setf *example-cleanup-fn* nil)))
    (setf *example-server* nil
          *example-dispatch-thread* nil
          *example-dispatch-stop-fn* nil
          *example-dispatch-error-fn* nil
          *example-cleanup-fn* nil)
    (format t "~&Stopped current example server.~%"))
  nil)

(defun remember-current-example (server thread stop-fn error-fn &optional cleanup-fn)
  (stop-current-example)
  (setf *example-server* server
        *example-dispatch-thread* thread
        *example-dispatch-stop-fn* stop-fn
        *example-dispatch-error-fn* error-fn
        *example-cleanup-fn* cleanup-fn)
  server)

(defun run-until-interrupted (server &optional thread stop-fn error-fn cleanup-fn)
  (remember-current-example server thread stop-fn error-fn cleanup-fn)
  (if (example-repl-mode-p)
      (progn
        (format t "~&Server running. Stop it with: (http-lisp-examples:stop-current-example)~%")
        server)
      (unwind-protect
           (progn
             (format t "~&Server running. Press Control-C to stop.~%")
             (loop (sleep 3600)))
        (stop-current-example))))

(defun hash-table-alist (table)
  (let (pairs)
    (maphash (lambda (key value)
               (push (cons key value) pairs))
             table)
    (sort pairs #'string< :key (lambda (pair) (princ-to-string (car pair))))))

(defun printable-trace-value (value)
  (cond
    ((hash-table-p value)
     (mapcar (lambda (pair)
               (cons (car pair) (printable-trace-value (cdr pair))))
             (hash-table-alist value)))
    ((stringp value) value)
    ((vectorp value)
     (coerce value 'list))
    (t value)))

(defun trace-value-summary (value)
  (let ((*print-pretty* nil)
        (*print-length* 8)
        (*print-level* 4))
    (prin1-to-string (printable-trace-value value))))

(defun trace-fields-summary (fields)
  (if (and (hash-table-p fields) (plusp (hash-table-count fields)))
      (with-output-to-string (stream)
        (loop for (name . value) in (hash-table-alist fields)
              for first-p = t then nil
              do (progn
                   (unless first-p
                     (write-string ", " stream))
                   (format stream "~A=~A" name (trace-value-summary value)))))
      "-"))

(defun trace-span-list (record)
  (coerce (gethash :current-spans record #()) 'list))

(defun print-trace-record (record &optional (stream *standard-output*))
  (format stream "~&[typed ~(~A~) ~(~A~)] ~A target=~A span=~A parent=~A follows=~A elapsed-ms=~,3F current=~S fields: ~A~%"
          (gethash :level record)
          (gethash :kind record)
          (gethash :name record)
          (gethash :target record)
          (gethash :span-id record)
          (gethash :parent-span-id record)
          (gethash :follows-span-id record)
          (/ (gethash :elapsed-nanos record 0) 1000000.0d0)
          (trace-span-list record)
          (trace-fields-summary (gethash :fields record))))

(defun drain-trace-records ()
  (loop while (poll-trace-record)))

(defun drain-trace-output ()
  (loop while (poll-trace-output)))

(defun print-captured-rust-trace-output (&key (timeout-ms 0) (stream *standard-output*))
  (let ((first-output (and (plusp timeout-ms)
                           (wait-trace-output :timeout-ms timeout-ms))))
    (when first-output
      (write-string first-output stream))
    (loop for output = (poll-trace-output)
          while output
          do (write-string output stream))
    (finish-output stream)))

(defun print-captured-rust-trace-output-if-repl (&key (timeout-ms 0))
  (when (example-repl-mode-p)
    (print-captured-rust-trace-output :timeout-ms timeout-ms)))

(defun wait-trace-name (name &key (timeout-ms 2000))
  (let ((deadline (+ (get-internal-real-time)
                     (ceiling (* timeout-ms internal-time-units-per-second) 1000))))
    (loop for record = (wait-trace-record :timeout-ms 100)
          when (and record (string= (gethash :name record) name))
            return record
          when (> (get-internal-real-time) deadline)
            do (return nil))))

(defun collect-trace-records (&key (timeout-ms 250))
  (let ((deadline (+ (get-internal-real-time)
                     (ceiling (* timeout-ms internal-time-units-per-second) 1000)))
        records)
    (loop for record = (wait-trace-record :timeout-ms 50)
          do (when record (push record records))
          until (> (get-internal-real-time) deadline))
    (nreverse records)))

(when (example-repl-mode-p)
  (stop-current-example))
