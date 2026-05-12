(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3002"
                :routes (list
                         (route :get "/ok"
                                (lambda (request)
                                  (declare (ignore request))
                                  (make-response :body "ok"))
                                :name :ok)
                         (route :get "/boom"
                                (lambda (request)
                                  (declare (ignore request))
                                  (error "example failure"))
                                 :name :boom)))))
  (use-middleware server
                  (lambda (next)
                    (lambda (request)
                      (let ((response (funcall next request)))
                        (setf (response-header response "x-example") "middleware")
                        response))))
  (set-error-handler server
                     (lambda (condition request)
                       (declare (ignore request))
                       (make-response :status 500 :body (format nil "handled: ~A" condition))))
  (format t "~&Try: curl -i http://127.0.0.1:3002/ok and /boom~%")
  (run-until-interrupted server))
