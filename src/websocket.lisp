;;;; websocket.lisp

(in-package #:http-lisp)

(defun request-websocket (request)
  (gethash :websocket request))

(defun accept-websocket (request &key headers)
  (declare (ignore request))
  (make-response :status 101 :headers headers))

(defun websocket-send (websocket kind data)
  (ffi-websocket-send (websocket-id websocket) kind data)
  websocket)

(defun websocket-send-text (websocket text)
  (websocket-send websocket :text text))

(defun websocket-send-binary (websocket bytes)
  (websocket-send websocket :binary bytes))

(defun websocket-close (websocket)
  (ffi-websocket-close (websocket-id websocket))
  websocket)

(defun websocket-poll (websocket)
  (ffi-websocket-poll (websocket-id websocket)))

(defun websocket-wait (websocket &key (timeout-ms 1000))
  (ffi-websocket-wait (websocket-id websocket) timeout-ms))
