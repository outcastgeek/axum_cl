(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3005"
                :stream-request-bodies t
                :routes (list
                         (route :post "/upload"
                                (lambda (request)
                                  (make-response :body (format nil "received: ~A"
                                                               (body-string (request-body request)))))
                                 :name :upload)))))
  (format t "~&Try: curl -X POST --data 'hello' http://127.0.0.1:3005/upload~%")
  (run-until-interrupted server))
