(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((routes (list
                (route :get "/users/:id"
                       (lambda (request)
                         (let ((params (gethash :path-params request)))
                           (make-response :body (format nil "user=~A" (gethash "id" params)))))
                       :name :user-show)
                (route :get "/links"
                       (lambda (request)
                         (make-response :body (url-for request :user-show :path-params '(("id" . 42)))))
                       :name :links)))
        (server (start-server :bind "127.0.0.1:3001" :routes routes)))
  (format t "~&Generated URL: ~A~%" (url-for server :user-show :path-params '(("id" . 7))))
  (format t "~&Try: curl http://127.0.0.1:3001/users/7 and /links~%")
  (run-until-interrupted server))
