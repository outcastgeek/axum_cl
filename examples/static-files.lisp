(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((public-directory (merge-pathnames "examples/public/" *project-directory*)))
  (ensure-directories-exist public-directory)
  (with-open-file (stream (merge-pathnames "hello.txt" public-directory)
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create)
    (write-line "hello static file" stream))
  (let* ((server (start-server
                  :bind "127.0.0.1:3006"
                  :routes (list
                           (route :get "/static/*path"
                                  (directory-static-handler public-directory)
                                   :name :static)))))
    (format t "~&Try: curl http://127.0.0.1:3006/static/hello.txt~%")
    (run-until-interrupted server)))
