;;;; ffi.lisp
;;;; The only Common Lisp module that talks directly to the Rust shared library.

(in-package #:http-lisp)

(defconstant +expected-http-abi-version+ 10)

(defconstant +http-feature-http1+ (ash 1 0))
(defconstant +http-feature-http2+ (ash 1 1))
(defconstant +http-feature-http3+ (ash 1 2))
(defconstant +http-feature-streaming+ (ash 1 3))
(defconstant +http-feature-client+ (ash 1 4))
(defconstant +http-feature-server+ (ash 1 5))
(defconstant +http-feature-route-tables+ (ash 1 6))
(defconstant +http-feature-named-routes+ (ash 1 7))
(defconstant +http-feature-websocket+ (ash 1 8))
(defconstant +http-feature-json+ (ash 1 9))
(defconstant +http-feature-cbor+ (ash 1 10))
(defconstant +http-feature-messagepack+ (ash 1 11))
(defconstant +http-feature-jsonl+ (ash 1 12))
(defconstant +http-feature-ndjson+ (ash 1 13))

(defconstant +required-http-features+
  (logior +http-feature-http1+
          +http-feature-http2+
          +http-feature-http3+
          +http-feature-streaming+
          +http-feature-client+
          +http-feature-server+
          +http-feature-route-tables+
          +http-feature-named-routes+
          +http-feature-websocket+
          +http-feature-json+
          +http-feature-cbor+
          +http-feature-messagepack+
          +http-feature-jsonl+
          +http-feature-ndjson+))

(defconstant +http-success+ 0)
(defconstant +http-error-null-pointer+ -1)
(defconstant +http-error-invalid-argument+ -2)
(defconstant +http-error-lock-poisoned+ -3)
(defconstant +http-error-duplicate-route-name+ -4)
(defconstant +http-error-duplicate-route+ -5)
(defconstant +http-error-runtime+ -6)
(defconstant +http-error-already-running+ -7)
(defconstant +http-error-not-running+ -8)
(defconstant +http-error-unsupported+ -9)
(defconstant +http-error-no-request+ 1)

(defconstant +http-stream-chunk-data+ 1)
(defconstant +http-stream-chunk-end+ 2)
(defconstant +http-stream-chunk-error+ 3)
(defconstant +http-stream-chunk-cancelled+ 4)
(defconstant +http-body-none+ 0)
(defconstant +http-body-buffer+ 1)
(defconstant +http-body-stream+ 2)
(defconstant +http-body-websocket+ 3)
(defconstant +http-body-json+ 4)
(defconstant +http-body-cbor+ 5)
(defconstant +http-body-messagepack+ 6)
(defconstant +http-body-jsonl+ 7)
(defconstant +http-body-ndjson+ 8)
(defconstant +http-json-null+ 0)
(defconstant +http-json-bool+ 1)
(defconstant +http-json-i64+ 2)
(defconstant +http-json-u64+ 3)
(defconstant +http-json-f64+ 4)
(defconstant +http-json-string+ 5)
(defconstant +http-json-array+ 6)
(defconstant +http-json-object+ 7)
(defconstant +http-websocket-message-text+ 1)
(defconstant +http-websocket-message-binary+ 2)
(defconstant +http-websocket-message-ping+ 3)
(defconstant +http-websocket-message-pong+ 4)
(defconstant +http-websocket-message-close+ 5)
(defconstant +http-websocket-message-error+ 6)

(cffi:defcstruct byte-slice
  (ptr :pointer)
  (len :size))

(cffi:defcstruct owned-buffer
  (ptr :pointer)
  (len :size)
  (owner :pointer))

(cffi:defcstruct http-header
  (name (:struct byte-slice))
  (value (:struct byte-slice)))

(cffi:defcstruct http-error
  (code :int32)
  (message (:struct owned-buffer)))

(cffi:defcstruct http-json-value
  (kind :uint8)
  (bool-value :uint8)
  (i64-value :int64)
  (u64-value :uint64)
  (f64-value :double)
  (string-value (:struct byte-slice))
  (elements :pointer)
  (element-count :size)
  (members :pointer)
  (member-count :size))

(cffi:defcstruct http-json-member
  (key (:struct byte-slice))
  (value (:struct http-json-value)))

(cffi:defcstruct http-json-owned-value
  (value (:struct http-json-value))
  (owner :pointer))

(cffi:defcstruct http-abi-info
  (abi-version :uint32)
  (feature-flags :uint64)
  (byte-slice-size :size)
  (owned-buffer-size :size)
  (request-event-size :size)
  (response-size :size)
  (route-spec-size :size)
  (stream-chunk-size :size)
  (websocket-message-size :size)
  (client-request-size :size)
  (completion-size :size)
  (json-value-size :size)
  (json-member-size :size)
  (json-owned-value-size :size))

(cffi:defcstruct http-route-param
  (name (:struct byte-slice))
  (value (:struct byte-slice)))

(cffi:defcstruct http-request-event
  (request-id :uint64)
  (method (:struct byte-slice))
  (uri (:struct byte-slice))
  (query-string (:struct byte-slice))
  (protocol (:struct byte-slice))
  (remote-addr (:struct byte-slice))
  (server-name (:struct byte-slice))
  (server-port :uint16)
  (scheme :uint8)
  (route-table-version :uint64)
  (route-id :uint64)
  (handler-id :uint64)
  (route-params :pointer)
  (route-param-count :size)
  (headers :pointer)
  (header-count :size)
  (body-kind :uint8)
  (body-stream-id :uint64)
  (body (:struct owned-buffer))
  (json (:struct http-json-owned-value)))

(cffi:defcstruct http-response
  (status :uint16)
  (headers :pointer)
  (header-count :size)
  (body-kind :uint8)
  (body-stream-id :uint64)
  (body (:struct byte-slice))
  (json (:struct http-json-value)))

(cffi:defcstruct http-stream-chunk
  (stream-id :uint64)
  (operation-id :uint64)
  (chunk-kind :uint8)
  (data (:struct owned-buffer))
  (error (:struct http-error)))

(cffi:defcstruct http-websocket-message
  (websocket-id :uint64)
  (message-kind :uint8)
  (data (:struct owned-buffer))
  (error (:struct http-error)))

(cffi:defcstruct http-route-spec
  (route-id :uint64)
  (name (:struct byte-slice))
  (handler-id :uint64)
  (methods :pointer)
  (method-count :size)
  (path-pattern (:struct byte-slice))
  (host-pattern (:struct byte-slice))
  (priority :int32))

(cffi:defcstruct http-client-request
  (method (:struct byte-slice))
  (url (:struct byte-slice))
  (headers :pointer)
  (header-count :size)
  (body-kind :uint8)
  (body-stream-id :uint64)
  (body (:struct byte-slice))
  (json (:struct http-json-value))
  (response-body-mode :uint8)
  (timeout-ms :uint64))

(cffi:defcstruct http-completion
  (operation-id :uint64)
  (completion-kind :uint8)
  (status :uint16)
  (headers :pointer)
  (header-count :size)
  (body-kind :uint8)
  (body-stream-id :uint64)
  (body (:struct owned-buffer))
  (json (:struct http-json-owned-value))
  (error (:struct http-error)))

(cffi:defcstruct http-server-config
  (bind-addr (:struct byte-slice))
  (tls-cert-path (:struct byte-slice))
  (tls-key-path (:struct byte-slice))
  (request-timeout-ms :uint64)
  (max-body-bytes :size)
  (stream-request-bodies :uint8)
  (enable-http3 :uint8))

(cffi:defcstruct http-server-state
  (running :uint8)
  (route-table-version :uint64)
  (queued-requests :size)
  (active-requests :size)
  (total-requests :uint64)
  (total-responses :uint64)
  (total-not-found :uint64)
  (total-method-not-allowed :uint64))

(cffi:defcfun ("http_abi_info" %http-abi-info) :int32 (out :pointer))
(cffi:defcfun ("http_server_new" %http-server-new) :int32 (out :pointer))
(cffi:defcfun ("http_server_free" %http-server-free) :void (server :pointer))
(cffi:defcfun ("http_server_start" %http-server-start) :int32 (server :pointer) (config :pointer))
(cffi:defcfun ("http_server_shutdown" %http-server-shutdown) :int32 (server :pointer) (mode :uint8) (timeout-ms :uint64))
(cffi:defcfun ("http_server_state" %http-server-state) :int32 (server :pointer) (out :pointer))
(cffi:defcfun ("http_server_poll_request" %http-server-poll-request) :int32 (server :pointer) (out :pointer))
(cffi:defcfun ("http_server_wait_request" %http-server-wait-request) :int32 (server :pointer) (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_request_event_free" %http-request-event-free) :void (event :pointer))
(cffi:defcfun ("http_server_respond" %http-server-respond) :int32 (server :pointer) (request-id :uint64) (response :pointer))
(cffi:defcfun ("http_routes_swap" %http-routes-swap) :int32 (server :pointer) (routes :pointer) (route-count :size) (route-table-version :uint64))
(cffi:defcfun ("http_routes_current_version" %http-routes-current-version) :int32 (server :pointer) (out-version :pointer))
(cffi:defcfun ("http_client_new" %http-client-new) :int32 (out :pointer))
(cffi:defcfun ("http_client_free" %http-client-free) :void (client :pointer))
(cffi:defcfun ("http_client_request_start" %http-client-request-start) :int32 (client :pointer) (request :pointer) (out-operation-id :pointer))
(cffi:defcfun ("http_completion_poll" %http-completion-poll) :int32 (client :pointer) (out :pointer))
(cffi:defcfun ("http_completion_wait" %http-completion-wait) :int32 (client :pointer) (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_completion_free" %http-completion-free) :void (completion :pointer))
(cffi:defcfun ("http_json_owned_value_free" %http-json-owned-value-free) :void (value :pointer))
(cffi:defcfun ("http_stream_new" %http-stream-new) :int32 (out-stream-id :pointer))
(cffi:defcfun ("http_stream_poll" %http-stream-poll) :int32 (stream-id :uint64) (out :pointer))
(cffi:defcfun ("http_stream_wait" %http-stream-wait) :int32 (stream-id :uint64) (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_stream_write" %http-stream-write) :int32 (stream-id :uint64) (chunk :pointer))
(cffi:defcfun ("http_stream_finish" %http-stream-finish) :int32 (stream-id :uint64))
(cffi:defcfun ("http_stream_cancel" %http-stream-cancel) :int32 (stream-id :uint64))
(cffi:defcfun ("http_stream_chunk_free" %http-stream-chunk-free) :void (chunk :pointer))
(cffi:defcfun ("http_websocket_send" %http-websocket-send) :int32 (websocket-id :uint64) (message-kind :uint8) (data :pointer))
(cffi:defcfun ("http_websocket_close" %http-websocket-close) :int32 (websocket-id :uint64))
(cffi:defcfun ("http_websocket_poll" %http-websocket-poll) :int32 (websocket-id :uint64) (out :pointer))
(cffi:defcfun ("http_websocket_wait" %http-websocket-wait) :int32 (websocket-id :uint64) (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_websocket_message_free" %http-websocket-message-free) :void (message :pointer))

(define-condition http-library-error (error)
  ((message :initarg :message :reader http-condition-message))
  (:report (lambda (condition stream)
             (format stream "~A" (http-condition-message condition)))))

(define-condition http-library-not-found (http-library-error)
  ((searched-paths :initarg :searched-paths :reader http-searched-paths))
  (:report (lambda (condition stream)
             (format stream "~A Searched: ~{~A~^, ~}"
                     (http-condition-message condition)
                     (http-searched-paths condition)))))

(define-condition http-abi-error (http-library-error) ())

(define-condition http-abi-call-failed (http-abi-error)
  ((code :initarg :code :reader http-condition-code))
  (:report (lambda (condition stream)
             (format stream "~A Code: ~A"
                     (http-condition-message condition)
                     (http-condition-code condition)))))

(define-condition http-abi-mismatch (http-abi-error)
  ((expected-version :initarg :expected-version :reader http-abi-expected-version)
   (actual-version :initarg :actual-version :reader http-abi-actual-version)
   (missing-features :initarg :missing-features :reader http-abi-missing-features)
   (size-mismatches :initarg :size-mismatches :reader http-abi-size-mismatches))
  (:report (lambda (condition stream)
             (format stream "~A Expected ABI ~A, got ~A. Missing features: ~A. Size mismatches: ~S"
                     (http-condition-message condition)
                     (http-abi-expected-version condition)
                     (http-abi-actual-version condition)
                     (http-abi-missing-features condition)
                     (http-abi-size-mismatches condition)))))

(defparameter *http-library-path* nil)
(defparameter *http-library* nil)
(defparameter *http-lisp-source-directory*
  (make-pathname :name nil
                 :type nil
                 :defaults (or *load-truename*
                               *compile-file-truename*
                               *default-pathname-defaults*)))

(defparameter *http-abi-size-slots*
  '((byte-slice-size byte-slice)
    (owned-buffer-size owned-buffer)
    (request-event-size http-request-event)
    (response-size http-response)
    (route-spec-size http-route-spec)
    (stream-chunk-size http-stream-chunk)
    (websocket-message-size http-websocket-message)
    (client-request-size http-client-request)
    (completion-size http-completion)
    (json-value-size http-json-value)
    (json-member-size http-json-member)
    (json-owned-value-size http-json-owned-value)))

(defvar *ffi-string-pointers* nil)
(defvar *ffi-array-pointers* nil)
(defvar *ffi-buffer-pointers* nil)

(defun http-shared-library-name ()
  #+darwin "libhttp_bridge.dylib"
  #+(and unix (not darwin)) "libhttp_bridge.so"
  #+windows "http_bridge.dll"
  #-(or darwin unix windows) "libhttp_bridge.so")

(defun http-lisp-source-directory ()
  (or (ignore-errors (asdf:system-source-directory :axum_cl))
      *http-lisp-source-directory*))

(defun candidate-http-library-paths ()
  (let ((name (http-shared-library-name))
        (source-directory (http-lisp-source-directory)))
    (remove nil
            (list *http-library-path*
                  (merge-pathnames (format nil "lib/debug/~A" name) source-directory)
                  (merge-pathnames (format nil "lib/release/~A" name) source-directory)
                  (merge-pathnames name source-directory)))))

(defun %probe-library-path (path)
  (and path (probe-file path)))

(defun %find-http-library-path (path)
  (let ((paths (if path (list path) (candidate-http-library-paths))))
    (or (some #'%probe-library-path paths)
        (error 'http-library-not-found
               :message "Unable to find the Rust HTTP shared library. Build it with `cargo build -p http_bridge` or set *http-library-path*."
               :searched-paths paths))))

(defun load-http-library (&key path (check-abi t))
  (let ((resolved-path (%find-http-library-path path)))
    (setf *http-library-path* resolved-path
          *http-library* (cffi:load-foreign-library resolved-path))
    (when check-abi
      (check-http-abi))
    *http-library*))

(defun %ffi-check-http-code (code operation)
  (unless (= code +http-success+)
    (error 'http-library-error
           :message (format nil "~A failed with Rust error code ~A." operation code)))
  code)

(defun %http-abi-slot (info slot)
  (cffi:foreign-slot-value info '(:struct http-abi-info) slot))

(defun %http-abi-info-plist (info)
  (list :abi-version (%http-abi-slot info 'abi-version)
        :feature-flags (%http-abi-slot info 'feature-flags)
        :byte-slice-size (%http-abi-slot info 'byte-slice-size)
        :owned-buffer-size (%http-abi-slot info 'owned-buffer-size)
        :request-event-size (%http-abi-slot info 'request-event-size)
        :response-size (%http-abi-slot info 'response-size)
        :route-spec-size (%http-abi-slot info 'route-spec-size)
        :stream-chunk-size (%http-abi-slot info 'stream-chunk-size)
        :websocket-message-size (%http-abi-slot info 'websocket-message-size)
        :client-request-size (%http-abi-slot info 'client-request-size)
        :completion-size (%http-abi-slot info 'completion-size)
        :json-value-size (%http-abi-slot info 'json-value-size)
        :json-member-size (%http-abi-slot info 'json-member-size)
        :json-owned-value-size (%http-abi-slot info 'json-owned-value-size)))

(defun read-http-abi-info ()
  (cffi:with-foreign-object (info '(:struct http-abi-info))
    (let ((code (%http-abi-info info)))
      (unless (= code +http-success+)
        (error 'http-abi-call-failed
               :message "Rust HTTP ABI info call failed."
               :code code))
      (%http-abi-info-plist info))))

(defun %missing-http-feature-flags (feature-flags)
  (let ((missing (logandc2 +required-http-features+ feature-flags)))
    (unless (zerop missing) missing)))

(defun %http-abi-size-mismatches (info)
  (loop for (slot struct-name) in *http-abi-size-slots*
        for actual = (getf info (intern (symbol-name slot) :keyword))
        for expected = (cffi:foreign-type-size `(:struct ,struct-name))
        unless (= actual expected)
          collect (list :struct struct-name :reported actual :expected expected)))

(defun check-http-abi ()
  (unless *http-library*
    (load-http-library :check-abi nil))
  (let* ((info (read-http-abi-info))
         (actual-version (getf info :abi-version))
         (feature-flags (getf info :feature-flags))
         (missing-features (%missing-http-feature-flags feature-flags))
         (size-mismatches (%http-abi-size-mismatches info)))
    (unless (and (= actual-version +expected-http-abi-version+)
                 (null missing-features)
                 (null size-mismatches))
      (error 'http-abi-mismatch
             :message "Rust HTTP shared library ABI does not match Lisp bindings."
             :expected-version +expected-http-abi-version+
             :actual-version actual-version
             :missing-features missing-features
             :size-mismatches size-mismatches))
    info))

(defun %ffi-byte-vector-to-string (vector)
  (coerce (loop for octet across vector collect (code-char octet)) 'string))

(defun %ffi-string-to-bytes (string)
  (let ((bytes (make-array (length string) :element-type '(unsigned-byte 8))))
    (loop for char across string
          for index from 0
          do (setf (aref bytes index) (char-code char)))
    bytes))

(defun %set-byte-slice (slice text)
  (let* ((string (string text))
         (pointer (cffi:foreign-string-alloc string :encoding :utf-8)))
    (push pointer *ffi-string-pointers*)
    (setf (cffi:foreign-slot-value slice '(:struct byte-slice) 'ptr) pointer
          (cffi:foreign-slot-value slice '(:struct byte-slice) 'len) (length string))))

(defun %set-byte-slice-bytes (slice bytes)
  (let ((length (length bytes)))
    (if (zerop length)
        (setf (cffi:foreign-slot-value slice '(:struct byte-slice) 'ptr) (cffi:null-pointer)
              (cffi:foreign-slot-value slice '(:struct byte-slice) 'len) 0)
        (let ((pointer (cffi:foreign-alloc :uchar :count length)))
          (push pointer *ffi-buffer-pointers*)
          (loop for index below length
                do (setf (cffi:mem-aref pointer :uchar index) (aref bytes index)))
          (setf (cffi:foreign-slot-value slice '(:struct byte-slice) 'ptr) pointer
                (cffi:foreign-slot-value slice '(:struct byte-slice) 'len) length)))))

(defun %with-byte-slice (value thunk)
  (let ((*ffi-string-pointers* nil)
        (*ffi-buffer-pointers* nil))
    (unwind-protect
         (cffi:with-foreign-object (slice '(:struct byte-slice))
           (cond
             ((stringp value) (%set-byte-slice slice value))
             ((typep value '(vector (unsigned-byte 8))) (%set-byte-slice-bytes slice value))
             (t (%set-byte-slice slice (princ-to-string value))))
           (funcall thunk slice))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
      (dolist (pointer *ffi-buffer-pointers*) (cffi:foreign-free pointer)))))

(defun %byte-slice->string (slice)
  (let ((pointer (cffi:foreign-slot-value slice '(:struct byte-slice) 'ptr))
        (length (cffi:foreign-slot-value slice '(:struct byte-slice) 'len)))
    (if (or (cffi:null-pointer-p pointer) (zerop length))
        ""
        (cffi:foreign-string-to-lisp pointer :count length :encoding :utf-8))))

(defun %owned-buffer->bytes (buffer)
  (let* ((pointer (cffi:foreign-slot-value buffer '(:struct owned-buffer) 'ptr))
         (length (cffi:foreign-slot-value buffer '(:struct owned-buffer) 'len))
         (bytes (make-array length :element-type '(unsigned-byte 8))))
    (unless (or (cffi:null-pointer-p pointer) (zerop length))
      (loop for index below length
            do (setf (aref bytes index) (cffi:mem-aref pointer :uchar index))))
    bytes))

(defun %copy-headers (pointer count)
  (let ((headers (make-hash-table :test 'equal)))
    (loop for index below count
          for header = (cffi:mem-aptr pointer '(:struct http-header) index)
          for name = (%byte-slice->string (cffi:foreign-slot-pointer header '(:struct http-header) 'name))
          for value = (%byte-slice->string (cffi:foreign-slot-pointer header '(:struct http-header) 'value))
          do (setf (gethash (string-downcase name) headers) value))
    headers))

(defun %copy-route-params (pointer count)
  (let ((params (make-hash-table :test 'equal)))
    (loop for index below count
          for param = (cffi:mem-aptr pointer '(:struct http-route-param) index)
          for name = (%byte-slice->string (cffi:foreign-slot-pointer param '(:struct http-route-param) 'name))
          for value = (%byte-slice->string (cffi:foreign-slot-pointer param '(:struct http-route-param) 'value))
          do (setf (gethash name params) value))
    params))

(defun %http-json-value->lisp (json)
  (let ((kind (cffi:foreign-slot-value json '(:struct http-json-value) 'kind)))
    (cond
      ((= kind +http-json-null+) :null)
      ((= kind +http-json-bool+)
       (not (zerop (cffi:foreign-slot-value json '(:struct http-json-value) 'bool-value))))
      ((= kind +http-json-i64+)
       (cffi:foreign-slot-value json '(:struct http-json-value) 'i64-value))
      ((= kind +http-json-u64+)
       (cffi:foreign-slot-value json '(:struct http-json-value) 'u64-value))
      ((= kind +http-json-f64+)
       (cffi:foreign-slot-value json '(:struct http-json-value) 'f64-value))
      ((= kind +http-json-string+)
       (%byte-slice->string (cffi:foreign-slot-pointer json '(:struct http-json-value) 'string-value)))
      ((= kind +http-json-array+)
       (let* ((count (cffi:foreign-slot-value json '(:struct http-json-value) 'element-count))
              (elements (cffi:foreign-slot-value json '(:struct http-json-value) 'elements))
              (values (make-array count)))
         (loop for index below count
               for element = (cffi:mem-aptr elements '(:struct http-json-value) index)
               do (setf (aref values index) (%http-json-value->lisp element)))
         values))
      ((= kind +http-json-object+)
       (let* ((count (cffi:foreign-slot-value json '(:struct http-json-value) 'member-count))
              (members (cffi:foreign-slot-value json '(:struct http-json-value) 'members))
              (object (make-hash-table :test 'equal)))
         (loop for index below count
               for member = (cffi:mem-aptr members '(:struct http-json-member) index)
               for key = (%byte-slice->string (cffi:foreign-slot-pointer member '(:struct http-json-member) 'key))
               for value = (%http-json-value->lisp (cffi:foreign-slot-pointer member '(:struct http-json-member) 'value))
               do (setf (gethash key object) value))
         object))
      (t (error 'http-library-error :message (format nil "Unknown JSON ABI value kind: ~A" kind))))))

(defun %http-json-owned-value->lisp (json)
  (%http-json-value->lisp (cffi:foreign-slot-pointer json '(:struct http-json-owned-value) 'value)))

(defun %structured-body-key (body-kind)
  (cond
    ((= body-kind +http-body-json+) :json)
    ((= body-kind +http-body-cbor+) :cbor)
    ((= body-kind +http-body-messagepack+) :messagepack)
    ((= body-kind +http-body-jsonl+) :jsonl)
    ((= body-kind +http-body-ndjson+) :ndjson)
    (t nil)))

(defun %structured-body-kind-p (body-kind)
  (not (null (%structured-body-key body-kind))))

(defconstant +json-i64-min+ (- (ash 1 63)))
(defconstant +json-i64-max+ (1- (ash 1 63)))
(defconstant +json-u64-max+ (1- (ash 1 64)))

(defun %clear-json-value (json)
  (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-null+
        (cffi:foreign-slot-value json '(:struct http-json-value) 'bool-value) 0
        (cffi:foreign-slot-value json '(:struct http-json-value) 'i64-value) 0
        (cffi:foreign-slot-value json '(:struct http-json-value) 'u64-value) 0
        (cffi:foreign-slot-value json '(:struct http-json-value) 'f64-value) 0d0
        (cffi:foreign-slot-value json '(:struct http-json-value) 'elements) (cffi:null-pointer)
        (cffi:foreign-slot-value json '(:struct http-json-value) 'element-count) 0
        (cffi:foreign-slot-value json '(:struct http-json-value) 'members) (cffi:null-pointer)
        (cffi:foreign-slot-value json '(:struct http-json-value) 'member-count) 0)
  (%set-byte-slice-bytes (cffi:foreign-slot-pointer json '(:struct http-json-value) 'string-value) #())
  json)

(defun %proper-list-length (value)
  (loop with tail = value
        for length from 0
        do (cond
             ((null tail) (return length))
             ((consp tail) (setf tail (cdr tail)))
             (t (error 'http-library-error :message "JSON arrays require proper lists.")))))

(defun %json-object-key (key)
  (unless (stringp key)
    (error 'http-library-error :message "JSON object keys must be strings."))
  key)

(defun %fill-json-array (json elements count element-at)
  (declare (ignore elements))
  (let ((element-pointer (if (zerop count)
                             (cffi:null-pointer)
                             (cffi:foreign-alloc '(:struct http-json-value) :count count))))
    (unless (zerop count)
      (push element-pointer *ffi-array-pointers*)
      (loop for index below count
            for element-json = (cffi:mem-aptr element-pointer '(:struct http-json-value) index)
            do (%fill-json-value (funcall element-at index) element-json)))
    (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-array+
          (cffi:foreign-slot-value json '(:struct http-json-value) 'elements) element-pointer
          (cffi:foreign-slot-value json '(:struct http-json-value) 'element-count) count)))

(defun %fill-json-object (json table)
  (let* ((count (hash-table-count table))
         (member-pointer (if (zerop count)
                             (cffi:null-pointer)
                             (cffi:foreign-alloc '(:struct http-json-member) :count count))))
    (unless (zerop count)
      (push member-pointer *ffi-array-pointers*)
      (let ((index 0))
        (maphash (lambda (key value)
                   (let ((member (cffi:mem-aptr member-pointer '(:struct http-json-member) index)))
                     (%set-byte-slice (cffi:foreign-slot-pointer member '(:struct http-json-member) 'key)
                                      (%json-object-key key))
                     (%fill-json-value value (cffi:foreign-slot-pointer member '(:struct http-json-member) 'value))
                     (incf index)))
                 table)))
    (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-object+
          (cffi:foreign-slot-value json '(:struct http-json-value) 'members) member-pointer
          (cffi:foreign-slot-value json '(:struct http-json-value) 'member-count) count)))

(defun %fill-json-value (value json)
  (%clear-json-value json)
  (cond
    ((eq value :null)
     (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-null+))
    ((eq value t)
     (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-bool+
           (cffi:foreign-slot-value json '(:struct http-json-value) 'bool-value) 1))
    ((null value)
     (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-bool+))
    ((integerp value)
     (cond
       ((<= +json-i64-min+ value +json-i64-max+)
        (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-i64+
              (cffi:foreign-slot-value json '(:struct http-json-value) 'i64-value) value))
       ((<= 0 value +json-u64-max+)
        (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-u64+
              (cffi:foreign-slot-value json '(:struct http-json-value) 'u64-value) value))
       (t (error 'http-library-error :message "JSON integers must fit in signed or unsigned 64-bit range."))))
    ((floatp value)
     (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-f64+
           (cffi:foreign-slot-value json '(:struct http-json-value) 'f64-value) (coerce value 'double-float)))
    ((stringp value)
     (setf (cffi:foreign-slot-value json '(:struct http-json-value) 'kind) +http-json-string+)
     (%set-byte-slice (cffi:foreign-slot-pointer json '(:struct http-json-value) 'string-value) value))
    ((hash-table-p value)
     (%fill-json-object json value))
    ((vectorp value)
     (%fill-json-array json value (length value) (lambda (index) (aref value index))))
    ((consp value)
     (%fill-json-array json value (%proper-list-length value) (lambda (index) (nth index value))))
    (t (error 'http-library-error :message (format nil "Unsupported JSON value: ~S" value))))
  json)

(defun ffi-server-new ()
  (unless *http-library* (load-http-library))
  (cffi:with-foreign-object (out :pointer)
    (%ffi-check-http-code (%http-server-new out) "http_server_new")
    (cffi:mem-ref out :pointer)))

(defun ffi-server-free (server-pointer)
  (%http-server-free server-pointer)
  nil)

(defun ffi-server-start (server-pointer &key bind tls-cert-path tls-key-path request-timeout-ms max-body-bytes stream-request-bodies enable-http3)
  (let ((*ffi-string-pointers* nil))
    (unwind-protect
         (cffi:with-foreign-object (config '(:struct http-server-config))
           (%set-byte-slice (cffi:foreign-slot-pointer config '(:struct http-server-config) 'bind-addr) bind)
           (%set-byte-slice (cffi:foreign-slot-pointer config '(:struct http-server-config) 'tls-cert-path) (or tls-cert-path ""))
           (%set-byte-slice (cffi:foreign-slot-pointer config '(:struct http-server-config) 'tls-key-path) (or tls-key-path ""))
           (setf (cffi:foreign-slot-value config '(:struct http-server-config) 'request-timeout-ms) request-timeout-ms
                 (cffi:foreign-slot-value config '(:struct http-server-config) 'max-body-bytes) max-body-bytes
                 (cffi:foreign-slot-value config '(:struct http-server-config) 'stream-request-bodies) (if stream-request-bodies 1 0)
                 (cffi:foreign-slot-value config '(:struct http-server-config) 'enable-http3) (if enable-http3 1 0))
           (%ffi-check-http-code (%http-server-start server-pointer config) "http_server_start"))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer)))))

(defun ffi-server-shutdown (server-pointer mode timeout-ms)
  (%http-server-shutdown server-pointer mode timeout-ms))

(defun ffi-server-state (server-pointer)
  (cffi:with-foreign-object (state '(:struct http-server-state))
    (%ffi-check-http-code (%http-server-state server-pointer state) "http_server_state")
    (list :running (not (zerop (cffi:foreign-slot-value state '(:struct http-server-state) 'running)))
          :route-table-version (cffi:foreign-slot-value state '(:struct http-server-state) 'route-table-version)
          :queued-requests (cffi:foreign-slot-value state '(:struct http-server-state) 'queued-requests)
          :active-requests (cffi:foreign-slot-value state '(:struct http-server-state) 'active-requests)
          :total-requests (cffi:foreign-slot-value state '(:struct http-server-state) 'total-requests)
          :total-responses (cffi:foreign-slot-value state '(:struct http-server-state) 'total-responses)
          :total-not-found (cffi:foreign-slot-value state '(:struct http-server-state) 'total-not-found)
          :total-method-not-allowed (cffi:foreign-slot-value state '(:struct http-server-state) 'total-method-not-allowed))))

(defun %ffi-route-name-string (name)
  (etypecase name
    (keyword (string-downcase (symbol-name name)))
    (symbol (string-downcase (symbol-name name)))
    (string name)))

(defun %set-route-spec (spec route)
  (let* ((methods (route-definition-methods route))
         (method-count (length methods))
         (methods-pointer (cffi:foreign-alloc '(:struct byte-slice) :count method-count)))
    (push methods-pointer *ffi-array-pointers*)
    (loop for method in methods
          for index from 0
          for method-slice = (cffi:mem-aptr methods-pointer '(:struct byte-slice) index)
          do (%set-byte-slice method-slice method))
    (setf (cffi:foreign-slot-value spec '(:struct http-route-spec) 'route-id) (route-definition-route-id route)
          (cffi:foreign-slot-value spec '(:struct http-route-spec) 'handler-id) (route-definition-handler-id route)
          (cffi:foreign-slot-value spec '(:struct http-route-spec) 'methods) methods-pointer
          (cffi:foreign-slot-value spec '(:struct http-route-spec) 'method-count) method-count
          (cffi:foreign-slot-value spec '(:struct http-route-spec) 'priority) (route-definition-priority route))
    (%set-byte-slice (cffi:foreign-slot-pointer spec '(:struct http-route-spec) 'name) (%ffi-route-name-string (route-definition-name route)))
    (%set-byte-slice (cffi:foreign-slot-pointer spec '(:struct http-route-spec) 'path-pattern) (route-definition-path-pattern route))
    (%set-byte-slice (cffi:foreign-slot-pointer spec '(:struct http-route-spec) 'host-pattern) (route-definition-host-pattern route))))

(defun ffi-routes-swap (server-pointer routes route-table-version)
  (let ((*ffi-string-pointers* nil)
        (*ffi-array-pointers* nil)
        (route-count (length routes)))
    (let ((specs (cffi:foreign-alloc '(:struct http-route-spec) :count route-count)))
      (push specs *ffi-array-pointers*)
      (unwind-protect
           (progn
             (loop for route in routes
                   for index from 0
                   for spec = (cffi:mem-aptr specs '(:struct http-route-spec) index)
                   do (%set-route-spec spec route))
             (%ffi-check-http-code (%http-routes-swap server-pointer specs route-count route-table-version) "http_routes_swap"))
        (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
        (dolist (pointer *ffi-array-pointers*) (cffi:foreign-free pointer))))))

(defun ffi-routes-current-version (server-pointer)
  (cffi:with-foreign-object (version :uint64)
    (%ffi-check-http-code (%http-routes-current-version server-pointer version) "http_routes_current_version")
    (cffi:mem-ref version :uint64)))

(defun %request-event->plist (event)
  (let ((header-pointer (cffi:foreign-slot-value event '(:struct http-request-event) 'headers))
        (header-count (cffi:foreign-slot-value event '(:struct http-request-event) 'header-count))
        (param-pointer (cffi:foreign-slot-value event '(:struct http-request-event) 'route-params))
        (param-count (cffi:foreign-slot-value event '(:struct http-request-event) 'route-param-count))
        (body-kind (cffi:foreign-slot-value event '(:struct http-request-event) 'body-kind)))
    (list :request-id (cffi:foreign-slot-value event '(:struct http-request-event) 'request-id)
          :method (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'method))
          :uri (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'uri))
          :query-string (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'query-string))
          :protocol (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'protocol))
          :remote-addr (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'remote-addr))
          :server-name (%byte-slice->string (cffi:foreign-slot-pointer event '(:struct http-request-event) 'server-name))
          :server-port (cffi:foreign-slot-value event '(:struct http-request-event) 'server-port)
          :scheme-code (cffi:foreign-slot-value event '(:struct http-request-event) 'scheme)
          :route-table-version (cffi:foreign-slot-value event '(:struct http-request-event) 'route-table-version)
          :route-id (cffi:foreign-slot-value event '(:struct http-request-event) 'route-id)
          :handler-id (cffi:foreign-slot-value event '(:struct http-request-event) 'handler-id)
          :path-params (%copy-route-params param-pointer param-count)
          :headers (%copy-headers header-pointer header-count)
          :body-kind body-kind
          :body-stream-id (cffi:foreign-slot-value event '(:struct http-request-event) 'body-stream-id)
          :body (%owned-buffer->bytes (cffi:foreign-slot-pointer event '(:struct http-request-event) 'body))
          :structured-body-key (%structured-body-key body-kind)
          :structured-body (when (%structured-body-kind-p body-kind)
                             (%http-json-owned-value->lisp
                              (cffi:foreign-slot-pointer event '(:struct http-request-event) 'json))))))

(defun %poll-or-wait-request-event (server-pointer wait timeout-ms)
  (cffi:with-foreign-object (event '(:struct http-request-event))
    (let ((code (if wait
                    (%http-server-wait-request server-pointer timeout-ms event)
                    (%http-server-poll-request server-pointer event))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_server_wait_request" "http_server_poll_request"))
           (unwind-protect (%request-event->plist event)
             (%http-request-event-free event)))))))

(defun ffi-server-poll-request (server-pointer)
  (%poll-or-wait-request-event server-pointer nil 0))

(defun ffi-server-wait-request (server-pointer timeout-ms)
  (%poll-or-wait-request-event server-pointer t timeout-ms))

(defun %flatten-headers (headers)
  (let (pairs)
    (cond
      ((hash-table-p headers)
       (maphash (lambda (name value)
                  (dolist (single-value (if (and (listp value) (not (stringp value))) value (list value)))
                    (push (cons (string-downcase (string name)) (princ-to-string single-value)) pairs)))
                headers))
      ((listp headers)
       (setf pairs
             (mapcar (lambda (pair)
                       (cons (string-downcase (string (car pair)))
                             (princ-to-string (cdr pair))))
                     headers))))
    (nreverse pairs)))

(defun %response-body-values (body)
  (cond
    ((null body) (values +http-body-none+ 0 #() nil))
    ((json-body-p body) (values +http-body-json+ 0 #() (json-body-value body)))
    ((cbor-body-p body) (values +http-body-cbor+ 0 #() (cbor-body-value body)))
    ((messagepack-body-p body) (values +http-body-messagepack+ 0 #() (messagepack-body-value body)))
    ((jsonl-body-p body) (values +http-body-jsonl+ 0 #() (jsonl-body-value body)))
    ((ndjson-body-p body) (values +http-body-ndjson+ 0 #() (ndjson-body-value body)))
    ((stream-body-p body) (values +http-body-stream+ (stream-body-stream-id body) #() nil))
    ((file-body-p body) (%response-body-values (%read-file-bytes (file-body-path body))))
    ((stringp body) (values +http-body-buffer+ 0 (%ffi-string-to-bytes body) nil))
    ((typep body '(vector (unsigned-byte 8))) (values +http-body-buffer+ 0 body nil))
    (t (%response-body-values (princ-to-string body)))))

(defun %fill-response-struct (response response-pointer)
  (let* ((headers (%flatten-headers (gethash :headers response)))
         (header-count (length headers))
         (header-pointer (if (zerop header-count)
                              (cffi:null-pointer)
                              (cffi:foreign-alloc '(:struct http-header) :count header-count))))
    (unless (zerop header-count)
      (push header-pointer *ffi-array-pointers*)
      (loop for (name . value) in headers
            for index from 0
            for header = (cffi:mem-aptr header-pointer '(:struct http-header) index)
            do (progn
                 (%set-byte-slice (cffi:foreign-slot-pointer header '(:struct http-header) 'name) name)
                 (%set-byte-slice (cffi:foreign-slot-pointer header '(:struct http-header) 'value) value))))
    (multiple-value-bind (body-kind body-stream-id body-bytes json-value)
        (%response-body-values (gethash :body response))
      (setf (cffi:foreign-slot-value response-pointer '(:struct http-response) 'status) (gethash :status response 200)
            (cffi:foreign-slot-value response-pointer '(:struct http-response) 'headers) header-pointer
            (cffi:foreign-slot-value response-pointer '(:struct http-response) 'header-count) header-count
            (cffi:foreign-slot-value response-pointer '(:struct http-response) 'body-kind) body-kind
            (cffi:foreign-slot-value response-pointer '(:struct http-response) 'body-stream-id) body-stream-id)
      (%set-byte-slice-bytes (cffi:foreign-slot-pointer response-pointer '(:struct http-response) 'body) body-bytes)
      (if (%structured-body-kind-p body-kind)
          (%fill-json-value json-value (cffi:foreign-slot-pointer response-pointer '(:struct http-response) 'json))
          (%clear-json-value (cffi:foreign-slot-pointer response-pointer '(:struct http-response) 'json))))))

(defun %call-with-response-struct (response thunk)
  (let ((*ffi-string-pointers* nil)
        (*ffi-buffer-pointers* nil)
        (*ffi-array-pointers* nil))
    (unwind-protect
         (cffi:with-foreign-object (response-pointer '(:struct http-response))
           (%fill-response-struct response response-pointer)
           (funcall thunk response-pointer))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
      (dolist (pointer *ffi-buffer-pointers*) (cffi:foreign-free pointer))
      (dolist (pointer *ffi-array-pointers*) (cffi:foreign-free pointer)))))

(defun response-map->response-struct (response response-pointer scratch)
  (declare (ignore scratch))
  (let ((*ffi-string-pointers* nil)
        (*ffi-buffer-pointers* nil)
        (*ffi-array-pointers* nil))
    (unwind-protect
         (%fill-response-struct response response-pointer)
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
      (dolist (pointer *ffi-buffer-pointers*) (cffi:foreign-free pointer))
      (dolist (pointer *ffi-array-pointers*) (cffi:foreign-free pointer))))
  response-pointer)

(defun ffi-server-respond (server-pointer request-id response)
  (%call-with-response-struct
   response
   (lambda (response-pointer)
     (%ffi-check-http-code (%http-server-respond server-pointer request-id response-pointer) "http_server_respond")))
  response)

(defun ffi-client-new ()
  (unless *http-library* (load-http-library))
  (cffi:with-foreign-object (out :pointer)
    (%ffi-check-http-code (%http-client-new out) "http_client_new")
    (cffi:mem-ref out :pointer)))

(defun ffi-client-free (client-pointer)
  (%http-client-free client-pointer)
  nil)

(defun %set-headers (request-pointer struct-name headers)
  (let* ((pairs (%flatten-headers headers))
         (header-count (length pairs))
         (header-pointer (if (zerop header-count)
                             (cffi:null-pointer)
                             (cffi:foreign-alloc '(:struct http-header) :count header-count))))
    (unless (zerop header-count)
      (push header-pointer *ffi-array-pointers*)
      (loop for (name . value) in pairs
            for index from 0
            for header = (cffi:mem-aptr header-pointer '(:struct http-header) index)
            do (progn
                 (%set-byte-slice (cffi:foreign-slot-pointer header '(:struct http-header) 'name) name)
                 (%set-byte-slice (cffi:foreign-slot-pointer header '(:struct http-header) 'value) value))))
    (setf (cffi:foreign-slot-value request-pointer struct-name 'headers) header-pointer
          (cffi:foreign-slot-value request-pointer struct-name 'header-count) header-count)))

(defun ffi-client-request-start (client-pointer method url &key headers body timeout-ms response-body-mode)
  (let ((*ffi-string-pointers* nil)
        (*ffi-buffer-pointers* nil)
        (*ffi-array-pointers* nil))
    (unwind-protect
         (cffi:with-foreign-objects ((request '(:struct http-client-request)) (operation-id :uint64))
           (%set-headers request '(:struct http-client-request) headers)
           (%set-byte-slice (cffi:foreign-slot-pointer request '(:struct http-client-request) 'method) (string-upcase (string method)))
           (%set-byte-slice (cffi:foreign-slot-pointer request '(:struct http-client-request) 'url) url)
            (multiple-value-bind (body-kind body-stream-id body-bytes json-value) (%response-body-values body)
              (setf (cffi:foreign-slot-value request '(:struct http-client-request) 'body-kind) body-kind
                    (cffi:foreign-slot-value request '(:struct http-client-request) 'body-stream-id) body-stream-id
                    (cffi:foreign-slot-value request '(:struct http-client-request) 'response-body-mode) response-body-mode
                    (cffi:foreign-slot-value request '(:struct http-client-request) 'timeout-ms) timeout-ms)
              (%set-byte-slice-bytes (cffi:foreign-slot-pointer request '(:struct http-client-request) 'body) body-bytes)
              (if (%structured-body-kind-p body-kind)
                  (%fill-json-value json-value (cffi:foreign-slot-pointer request '(:struct http-client-request) 'json))
                  (%clear-json-value (cffi:foreign-slot-pointer request '(:struct http-client-request) 'json))))
            (%ffi-check-http-code (%http-client-request-start client-pointer request operation-id) "http_client_request_start")
           (cffi:mem-ref operation-id :uint64))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
      (dolist (pointer *ffi-buffer-pointers*) (cffi:foreign-free pointer))
      (dolist (pointer *ffi-array-pointers*) (cffi:foreign-free pointer)))))

(defun completion->response-map (completion)
  (let ((response (make-hash-table :test 'eq))
        (body-kind (getf completion :body-kind))
        (structured-key (getf completion :structured-body-key)))
    (setf (gethash :operation-id response) (getf completion :operation-id)
          (gethash :status response) (getf completion :status)
          (gethash :headers response) (getf completion :headers))
    (setf (gethash :body response)
          (cond
            ((= body-kind +http-body-stream+) (stream-body (getf completion :body-stream-id)))
            (structured-key (getf completion :structured-body))
            (t (getf completion :body))))
    (when structured-key
      (setf (gethash structured-key response) (getf completion :structured-body)))
    response))

(defun %completion->plist (completion)
  (let ((kind (cffi:foreign-slot-value completion '(:struct http-completion) 'completion-kind)))
    (if (= kind 1)
        (let ((body-kind (cffi:foreign-slot-value completion '(:struct http-completion) 'body-kind)))
          (list :operation-id (cffi:foreign-slot-value completion '(:struct http-completion) 'operation-id)
                :status (cffi:foreign-slot-value completion '(:struct http-completion) 'status)
                :headers (%copy-headers (cffi:foreign-slot-value completion '(:struct http-completion) 'headers)
                                        (cffi:foreign-slot-value completion '(:struct http-completion) 'header-count))
                :body-kind body-kind
                :body-stream-id (cffi:foreign-slot-value completion '(:struct http-completion) 'body-stream-id)
                :body (%owned-buffer->bytes (cffi:foreign-slot-pointer completion '(:struct http-completion) 'body))
                :structured-body-key (%structured-body-key body-kind)
                :structured-body (when (%structured-body-kind-p body-kind)
                                   (%http-json-owned-value->lisp
                                    (cffi:foreign-slot-pointer completion '(:struct http-completion) 'json)))))
        (let* ((error-pointer (cffi:foreign-slot-pointer completion '(:struct http-completion) 'error))
               (message (%owned-buffer->bytes (cffi:foreign-slot-pointer error-pointer '(:struct http-error) 'message))))
          (error 'http-library-error
                 :message (format nil "HTTP client operation failed: ~A" (%ffi-byte-vector-to-string message)))))))

(defun %poll-or-wait-completion (client-pointer wait timeout-ms)
  (cffi:with-foreign-object (completion '(:struct http-completion))
    (let ((code (if wait
                    (%http-completion-wait client-pointer timeout-ms completion)
                    (%http-completion-poll client-pointer completion))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_completion_wait" "http_completion_poll"))
           (unwind-protect (completion->response-map (%completion->plist completion))
             (%http-completion-free completion)))))))

(defun ffi-completion-poll (client-pointer)
  (%poll-or-wait-completion client-pointer nil 0))

(defun ffi-completion-wait (client-pointer timeout-ms)
  (%poll-or-wait-completion client-pointer t timeout-ms))

(defun ffi-stream-new ()
  (unless *http-library* (load-http-library))
  (cffi:with-foreign-object (stream-id :uint64)
    (%ffi-check-http-code (%http-stream-new stream-id) "http_stream_new")
    (cffi:mem-ref stream-id :uint64)))

(defun ffi-stream-write (stream-id chunk)
  (%with-byte-slice chunk
    (lambda (slice)
      (%ffi-check-http-code (%http-stream-write stream-id slice) "http_stream_write")))
  stream-id)

(defun ffi-stream-finish (stream-id)
  (%ffi-check-http-code (%http-stream-finish stream-id) "http_stream_finish")
  stream-id)

(defun ffi-stream-cancel (stream-id)
  (%ffi-check-http-code (%http-stream-cancel stream-id) "http_stream_cancel")
  stream-id)

(defun stream-chunk->lisp-value (chunk)
  (let ((kind (cffi:foreign-slot-value chunk '(:struct http-stream-chunk) 'chunk-kind)))
    (cond
      ((= kind +http-stream-chunk-data+) (%owned-buffer->bytes (cffi:foreign-slot-pointer chunk '(:struct http-stream-chunk) 'data)))
      ((= kind +http-stream-chunk-end+) :end)
      ((= kind +http-stream-chunk-cancelled+) :cancelled)
      ((= kind +http-stream-chunk-error+)
       (let* ((error-pointer (cffi:foreign-slot-pointer chunk '(:struct http-stream-chunk) 'error))
              (message (%owned-buffer->bytes (cffi:foreign-slot-pointer error-pointer '(:struct http-error) 'message))))
         (error 'http-library-error :message (format nil "HTTP stream error: ~A" (%ffi-byte-vector-to-string message)))))
      (t (error 'http-library-error :message (format nil "Unknown stream chunk kind: ~A" kind))))))

(defun %poll-or-wait-stream (stream-id wait timeout-ms)
  (cffi:with-foreign-object (chunk '(:struct http-stream-chunk))
    (let ((code (if wait (%http-stream-wait stream-id timeout-ms chunk) (%http-stream-poll stream-id chunk))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_stream_wait" "http_stream_poll"))
           (unwind-protect (stream-chunk->lisp-value chunk)
             (%http-stream-chunk-free chunk)))))))

(defun ffi-stream-poll (stream-id)
  (%poll-or-wait-stream stream-id nil 0))

(defun ffi-stream-wait (stream-id timeout-ms)
  (%poll-or-wait-stream stream-id t timeout-ms))

(defun %websocket-message-kind (kind)
  (ecase kind
    (:text +http-websocket-message-text+)
    (:binary +http-websocket-message-binary+)
    (:ping +http-websocket-message-ping+)
    (:pong +http-websocket-message-pong+)
    (:close +http-websocket-message-close+)))

(defun ffi-websocket-send (websocket-id kind data)
  (%with-byte-slice data
    (lambda (slice)
      (%ffi-check-http-code (%http-websocket-send websocket-id (%websocket-message-kind kind) slice) "http_websocket_send")))
  websocket-id)

(defun ffi-websocket-close (websocket-id)
  (%ffi-check-http-code (%http-websocket-close websocket-id) "http_websocket_close")
  websocket-id)

(defun websocket-message->lisp-value (message)
  (let ((kind (cffi:foreign-slot-value message '(:struct http-websocket-message) 'message-kind))
        (data (%owned-buffer->bytes (cffi:foreign-slot-pointer message '(:struct http-websocket-message) 'data))))
    (cond
      ((= kind +http-websocket-message-text+) (list :kind :text :data (%ffi-byte-vector-to-string data)))
      ((= kind +http-websocket-message-binary+) (list :kind :binary :data data))
      ((= kind +http-websocket-message-ping+) (list :kind :ping :data data))
      ((= kind +http-websocket-message-pong+) (list :kind :pong :data data))
      ((= kind +http-websocket-message-close+) (list :kind :close :data data))
      ((= kind +http-websocket-message-error+)
       (let* ((error-pointer (cffi:foreign-slot-pointer message '(:struct http-websocket-message) 'error))
              (error-message (%owned-buffer->bytes (cffi:foreign-slot-pointer error-pointer '(:struct http-error) 'message))))
         (error 'http-library-error :message (format nil "HTTP websocket error: ~A" (%ffi-byte-vector-to-string error-message)))))
      (t (error 'http-library-error :message (format nil "Unknown websocket message kind: ~A" kind))))))

(defun %poll-or-wait-websocket (websocket-id wait timeout-ms)
  (cffi:with-foreign-object (message '(:struct http-websocket-message))
    (let ((code (if wait (%http-websocket-wait websocket-id timeout-ms message) (%http-websocket-poll websocket-id message))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_websocket_wait" "http_websocket_poll"))
           (unwind-protect (websocket-message->lisp-value message)
             (%http-websocket-message-free message)))))))

(defun ffi-websocket-poll (websocket-id)
  (%poll-or-wait-websocket websocket-id nil 0))

(defun ffi-websocket-wait (websocket-id timeout-ms)
  (%poll-or-wait-websocket websocket-id t timeout-ms))
