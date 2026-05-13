(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3015"
               :routes (list
                        (route :get "/status"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-messagepack-response
                                  (json-object "ok" t
                                               "format" "messagepack"
                                               "items" (json-array "a" "b"))))
                               :name :status)
                        (route :post "/echo"
                               (lambda (request)
                                 (make-messagepack-response
                                  (json-object "received" (request-messagepack request))))
                               :name :echo)))))
  (format t "~&Try: curl -s http://127.0.0.1:3015/status | xxd -p~%")
  (format t "~&MessagePack request/response bodies are encoded and decoded by Rust; Lisp handlers see hash tables and vectors.~%")
  (run-until-interrupted server))
