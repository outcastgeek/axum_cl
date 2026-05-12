(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(let* ((server (start-server
                :bind "127.0.0.1:3007"
                :routes (list
                         (route :get "/ws"
                                (lambda (request)
                                   (let ((websocket (request-websocket request)))
                                     (run-blocking-task
                                      (lambda ()
                                        (handler-case
                                            (loop for message = (websocket-wait websocket :timeout-ms 30000)
                                                  while message
                                                  until (eq (getf message :kind) :close)
                                                  do (case (getf message :kind)
                                                       (:text (websocket-send-text websocket (format nil "echo: ~A" (getf message :data))))
                                                       (:binary (websocket-send-binary websocket (getf message :data)))))
                                          (http-library-error () nil))))
                                     (accept-websocket request)))
                                 :name :websocket)))))
  (format t "~&WebSocket endpoint: ws://127.0.0.1:3007/ws~%")
  (run-until-interrupted server))
