(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(multiple-value-bind (cert-path key-path) (ensure-example-tls-files)
  (let* ((server (start-server
                  :bind "127.0.0.1:3443"
                  :tls-cert-path cert-path
                  :tls-key-path key-path
                  :enable-http3 t
                  :routes (list
                           (route :get "/secure"
                                  (lambda (request)
                                    (make-response :body (format nil "scheme=~A" (gethash :scheme request))))
                                   :name :secure)))))
    (format t "~&Try: curl -k https://127.0.0.1:3443/secure~%")
    (format t "~&HTTP/3 is enabled on the same address for HTTP/3-capable clients.~%")
    (run-until-interrupted server)))
