;;;; streams.lisp

(in-package #:http-lisp)

(defun make-http-stream ()
  (ffi-stream-new))

(defun stream-write (stream-id chunk)
  (ffi-stream-write stream-id chunk))

(defun stream-finish (stream-id)
  (ffi-stream-finish stream-id))

(defun stream-cancel (stream-id)
  (ffi-stream-cancel stream-id))

(defun stream-poll (stream-id)
  (ffi-stream-poll stream-id))

(defun stream-wait (stream-id &key (timeout-ms 1000))
  (ffi-stream-wait stream-id timeout-ms))
