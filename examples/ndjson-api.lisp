(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3017"
               :routes (list
                        (route :get "/records"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-ndjson-response
                                  (json-array (json-object "id" 1 "name" "ada")
                                              (json-object "id" 2 "name" "grace"))))
                               :name :records)
                        (route :post "/echo"
                               (lambda (request)
                                 (make-ndjson-response (request-ndjson request)))
                               :name :echo)))))
  (format t "~&Try: curl http://127.0.0.1:3017/records~%")
  (format t "~&Try: printf '{\"id\":1}\n{\"id\":2}\n' | curl -s -H 'content-type: application/x-ndjson' --data-binary @- http://127.0.0.1:3017/echo~%")
  (run-until-interrupted server))
