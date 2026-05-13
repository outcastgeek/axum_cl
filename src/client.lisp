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

(defun %single-request-body (body formats)
  (let ((supplied-count (if body 1 0))
        (wrapped-body body))
    (dolist (format formats)
      (when (third format)
        (incf supplied-count)
        (setf wrapped-body (funcall (first format) (second format)))))
    (when (> supplied-count 1)
      (error 'http-library-error :message "Use only one request body argument."))
    wrapped-body))

(defun client-request-start (client method url &key headers body (json nil json-supplied-p) (cbor nil cbor-supplied-p) (messagepack nil messagepack-supplied-p) (jsonl nil jsonl-supplied-p) (ndjson nil ndjson-supplied-p) (timeout-ms 30000) (response-body-mode :buffer))
  (ffi-client-request-start (client-pointer client)
                            method
                            url
                            :headers headers
                            :body (%single-request-body
                                   body
                                   (list (list #'json-body json json-supplied-p)
                                         (list #'cbor-body cbor cbor-supplied-p)
                                         (list #'messagepack-body messagepack messagepack-supplied-p)
                                         (list #'jsonl-body jsonl jsonl-supplied-p)
                                         (list #'ndjson-body ndjson ndjson-supplied-p)))
                            :timeout-ms timeout-ms
                            :response-body-mode (%response-body-mode response-body-mode)))

(defun poll-completion (client)
  (ffi-completion-poll (client-pointer client)))

(defun wait-completion (client &key (timeout-ms 30000))
  (ffi-completion-wait (client-pointer client) timeout-ms))
