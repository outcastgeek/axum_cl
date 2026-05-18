;;;; models.lisp

(in-package #:http-lisp)

(defclass server ()
  ((pointer :initarg :pointer :reader server-pointer)
   (freed-p :initform nil :accessor server-freed-p)
   (dispatch-kernel :initform nil :accessor server-dispatch-kernel)
   (dispatch-channel :initform nil :accessor server-dispatch-channel)
   (dispatch-stop-p :initform nil :accessor server-dispatch-stop-p)
   (dispatch-running-p :initform nil :accessor server-dispatch-running-p)
   (dispatch-error :initform nil :accessor server-dispatch-error)
   (application-kernel :initform nil :accessor server-application-kernel)
   (blocking-kernel :initform nil :accessor server-blocking-kernel)
   (route-table-version :initform 0 :accessor server-route-table-version)
   (handlers :initform (make-hash-table) :accessor server-handlers)
   (named-routes :initform (make-hash-table :test 'equal) :accessor server-named-routes)
   (routes :initform nil :accessor server-routes)
   (middleware :initform nil :accessor server-middleware)
   (error-handler :initform nil :accessor server-error-handler)))

(defclass client ()
  ((pointer :initarg :pointer :reader client-pointer)))

(defclass websocket ()
  ((id :initarg :id :reader websocket-id)))

(defclass trace-span ()
  ((pointer :initarg :pointer :reader trace-span-pointer)
   (id :initarg :id :reader trace-span-id)
   (closed-p :initform nil :accessor trace-span-closed-p)))

(defclass trace-span-entry ()
  ((pointer :initarg :pointer :reader trace-span-entry-pointer)
   (closed-p :initform nil :accessor trace-span-entry-closed-p)))

(defclass async-task ()
  ((channel :initarg :channel :reader async-task-channel)
   (server :initarg :server :reader async-task-server)
   (pool :initarg :pool :reader async-task-pool)))

(defclass deferred-response ()
  ((request-id :initarg :request-id :reader deferred-response-request-id)))

(defun deferred-response-p (value)
  (typep value 'deferred-response))

(defun make-websocket (id)
  (make-instance 'websocket :id id))

(defstruct (route-definition (:constructor %make-route-definition))
  route-id
  handler-id
  name
  methods
  path-pattern
  host-pattern
  priority
  handler)

(defstruct (file-body (:constructor file-body (path)))
  path)

(defstruct (stream-body (:constructor stream-body (stream-id)))
  stream-id)

(defstruct (json-body (:constructor json-body (value)))
  value)

(defstruct (cbor-body (:constructor cbor-body (value)))
  value)

(defstruct (messagepack-body (:constructor messagepack-body (value)))
  value)

(defstruct (jsonl-body (:constructor jsonl-body (value)))
  value)

(defstruct (ndjson-body (:constructor ndjson-body (value)))
  value)

(defun %read-file-bytes (path)
  (with-open-file (stream path :direction :input :element-type '(unsigned-byte 8))
    (let* ((length (file-length stream))
           (bytes (make-array length :element-type '(unsigned-byte 8))))
      (read-sequence bytes stream)
      bytes)))
