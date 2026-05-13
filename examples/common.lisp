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

(pushnew cl-user::*http-lisp-project-directory* asdf:*central-registry* :test #'equal)
(asdf:load-system :axum_cl)

(defpackage #:http-lisp-examples
  (:use #:cl #:http-lisp))

(in-package #:http-lisp-examples)

(defparameter *examples-directory* cl-user::*http-lisp-examples-directory*)
(defparameter *project-directory* cl-user::*http-lisp-project-directory*)
(defparameter *examples-tmp-directory*
  (merge-pathnames "examples/tmp/" *project-directory*))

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

(defun run-until-interrupted (server &optional thread stop-fn error-fn)
  (unwind-protect
       (progn
         (format t "~&Server running. Press Control-C to stop.~%")
         (loop (sleep 3600)))
    (when stop-fn
      (stop-dispatch-loop thread stop-fn error-fn))
    (stop-server server)
    (free-server server)))
