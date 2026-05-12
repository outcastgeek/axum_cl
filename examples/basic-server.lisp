(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3000"
               :routes (list
                        (route :get "/hello"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-response :body "hello from Common Lisp"))
                               :name :hello)))))
  (format t "~&Try: curl http://127.0.0.1:3000/hello~%")
  (run-until-interrupted server))
