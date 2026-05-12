(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3003"
                :routes (list
                         (route :get "/client-target"
                                (lambda (request)
                                  (declare (ignore request))
                                  (make-response :body "client-ok"))
                                :name :target))))
       (thread nil)
       (stop nil)
       (error nil)
       (client nil))
  (unwind-protect
       (progn
         (multiple-value-setq (thread stop error) (start-dispatch-loop server))
         (sleep 0.2)
         (setf client (make-client))
         (client-request-start client :get "http://127.0.0.1:3003/client-target")
         (let ((response (wait-completion client :timeout-ms 5000)))
           (format t "~&Status: ~A~%Body: ~A~%"
                   (gethash :status response)
                   (response-body-string response))))
    (when client (free-client client))
    (stop-dispatch-loop thread stop error)
    (stop-server server)
    (free-server server)))
