(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3009"
               :routes (list
                        (route :get "/status"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-json-response
                                  (json-object "ok" t
                                               "service" "json-api"
                                               "features" (json-array "serde" "cffi"))))
                               :name :status)
                        (route :post "/echo"
                               (lambda (request)
                                 (make-json-response
                                  (json-object "received" (request-json request))))
                               :name :echo)))))
  (format t "~&Try: curl http://127.0.0.1:3009/status~%")
  (format t "~&Try: curl -s -H 'content-type: application/json' --data '{\"name\":\"ada\"}' http://127.0.0.1:3009/echo~%")
  (run-until-interrupted server))
