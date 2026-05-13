(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3016"
               :routes (list
                        (route :get "/records"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-jsonl-response
                                  (json-array (json-object "id" 1 "name" "ada")
                                              (json-object "id" 2 "name" "grace"))))
                               :name :records)
                        (route :post "/echo"
                               (lambda (request)
                                 (make-jsonl-response (request-jsonl request)))
                               :name :echo)))))
  (format t "~&Try: curl http://127.0.0.1:3016/records~%")
  (format t "~&Try: printf '{\"id\":1}\n{\"id\":2}\n' | curl -s -H 'content-type: application/jsonl' --data-binary @- http://127.0.0.1:3016/echo~%")
  (run-until-interrupted server))
