(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3004"
                :routes (list
                         (route :get "/events"
                                (lambda (request)
                                   (declare (ignore request))
                                   (let ((stream-id (make-http-stream)))
                                     (run-application-task
                                      (lambda ()
                                        (unwind-protect
                                             (dotimes (index 3)
                                               (stream-write stream-id (format nil "event ~A~%" index))
                                               (sleep 1))
                                          (stream-finish stream-id))))
                                     (make-response :body (stream-body stream-id))))
                                 :name :events)))))
  (format t "~&Try: curl -N http://127.0.0.1:3004/events~%")
  (run-until-interrupted server))
