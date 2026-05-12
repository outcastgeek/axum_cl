;;;; client.lisp

(in-package #:http-lisp)

(defun make-client ()
  (make-instance 'client :pointer (ffi-client-new)))

(defun free-client (client)
  (ffi-client-free (client-pointer client)))

(defun %response-body-mode (mode)
  (ecase mode
    (:buffer 0)
    (:stream 1)))

(defun client-request-start (client method url &key headers body (timeout-ms 30000) (response-body-mode :buffer))
  (ffi-client-request-start (client-pointer client)
                            method
                            url
                            :headers headers
                            :body body
                            :timeout-ms timeout-ms
                            :response-body-mode (%response-body-mode response-body-mode)))

(defun poll-completion (client)
  (ffi-completion-poll (client-pointer client)))

(defun wait-completion (client &key (timeout-ms 30000))
  (ffi-completion-wait (client-pointer client) timeout-ms))
