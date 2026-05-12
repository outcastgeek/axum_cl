(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3008"
                :routes (list
                          (route :get "/"
                                 (lambda (request)
                                   (make-response :body (format nil "home link: ~A"
                                                                (url-for request :user :path-params '(("id" . 10))))))
                                 :name :home
                                 :priority -10)
                         (route :get "/users/:id"
                                  (lambda (request)
                                  (make-response :body (format nil "user ~A"
                                                               (gethash "id" (gethash :path-params request)))))
                                :name :user)
                          (route :post "/echo"
                                 (lambda (request)
                                   (make-response :body (body-string (request-body request))))
                                 :name :echo)))))
  (format t "~&Try: /, /users/10, and POST /echo~%")
  (run-until-interrupted server))
