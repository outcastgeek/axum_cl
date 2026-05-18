;;;; axum_cl.asd

(asdf:defsystem #:axum_cl
  :description "Common Lisp HTTP API over Rust async HTTP backends."
  :license "UNLICENSED"
  :version "0.0.1"
  :serial t
  :depends-on (#:cffi
               #:bordeaux-threads
               #:lparallel)
  :components ((:module "src"
                 :serial t
                 :components ((:file "package")
                             (:file "models")
                              (:file "ffi")
                              (:file "helpers")
                              (:file "execution")
                              (:file "tracing")
                              (:file "routes")
                             (:file "streams")
                             (:file "websocket")
                             (:file "client")
                             (:file "axum_cl"))))
  :in-order-to ((asdf:test-op (asdf:test-op "axum_cl/tests"))))

(asdf:defsystem #:axum_cl/tests
  :description "Integration tests for axum_cl."
  :license "UNLICENSED"
  :serial t
  :depends-on (#:axum_cl)
  :components ((:module "tests"
                :serial t
                :components ((:file "package")
                             (:module "integration"
                              :serial t
                              :components ((:file "smoke-live"))))))
  :perform (asdf:test-op (operation component)
             (declare (ignore operation component))
             (uiop:symbol-call '#:http-lisp-tests '#:run-smoke)))
