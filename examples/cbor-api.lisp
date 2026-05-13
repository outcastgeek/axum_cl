(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let ((server (start-server
               :bind "127.0.0.1:3014"
               :routes (list
                        (route :get "/status"
                               (lambda (request)
                                 (declare (ignore request))
                                 (make-cbor-response
                                  (json-object "ok" t
                                               "format" "cbor"
                                               "items" (json-array 1 2 3))))
                               :name :status)
                        (route :post "/echo"
                               (lambda (request)
                                 (make-cbor-response
                                  (json-object "received" (request-cbor request))))
                               :name :echo)))))
  (format t "~&Try: curl -s http://127.0.0.1:3014/status | xxd -p~%")
  (format t "~&CBOR request/response bodies are encoded and decoded by Rust; Lisp handlers see hash tables and vectors.~%")
  (run-until-interrupted server))
