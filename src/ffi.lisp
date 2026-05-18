;;;; ffi.lisp
;;;; The only Common Lisp module that talks directly to the Rust shared library.

(in-package #:http-lisp)

(defmacro define-ffi-constant (name value)
  #+sbcl
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (handler-bind ((sb-ext:defconstant-uneql
                     (lambda (condition)
                       (declare (ignore condition))
                       (invoke-restart 'continue))))
       (defconstant ,name ,value)))
  #-sbcl
  `(defconstant ,name ,value))

(define-ffi-constant +expected-http-abi-version+ 15)

(define-ffi-constant +http-feature-http1+ (ash 1 0))
(define-ffi-constant +http-feature-http2+ (ash 1 1))
(define-ffi-constant +http-feature-http3+ (ash 1 2))
(define-ffi-constant +http-feature-streaming+ (ash 1 3))
(define-ffi-constant +http-feature-client+ (ash 1 4))
(define-ffi-constant +http-feature-server+ (ash 1 5))
(define-ffi-constant +http-feature-route-tables+ (ash 1 6))
(define-ffi-constant +http-feature-named-routes+ (ash 1 7))
(define-ffi-constant +http-feature-websocket+ (ash 1 8))
(define-ffi-constant +http-feature-json+ (ash 1 9))
(define-ffi-constant +http-feature-cbor+ (ash 1 10))
(define-ffi-constant +http-feature-messagepack+ (ash 1 11))
(define-ffi-constant +http-feature-jsonl+ (ash 1 12))
(define-ffi-constant +http-feature-ndjson+ (ash 1 13))
(define-ffi-constant +http-feature-tracing+ (ash 1 14))

(define-ffi-constant +required-http-features+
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
           +http-feature-ndjson+
           +http-feature-tracing+))

(define-ffi-constant +http-success+ 0)
(define-ffi-constant +http-error-null-pointer+ -1)
(define-ffi-constant +http-error-invalid-argument+ -2)
(define-ffi-constant +http-error-lock-poisoned+ -3)
(define-ffi-constant +http-error-duplicate-route-name+ -4)
(define-ffi-constant +http-error-duplicate-route+ -5)
(define-ffi-constant +http-error-runtime+ -6)
(define-ffi-constant +http-error-already-running+ -7)
(define-ffi-constant +http-error-not-running+ -8)
(define-ffi-constant +http-error-unsupported+ -9)
(define-ffi-constant +http-error-no-request+ 1)

(define-ffi-constant +http-stream-chunk-data+ 1)
(define-ffi-constant +http-stream-chunk-end+ 2)
(define-ffi-constant +http-stream-chunk-error+ 3)
(define-ffi-constant +http-stream-chunk-cancelled+ 4)
(define-ffi-constant +http-body-none+ 0)
(define-ffi-constant +http-body-buffer+ 1)
(define-ffi-constant +http-body-stream+ 2)
(define-ffi-constant +http-body-websocket+ 3)
(define-ffi-constant +http-body-json+ 4)
(define-ffi-constant +http-body-cbor+ 5)
(define-ffi-constant +http-body-messagepack+ 6)
(define-ffi-constant +http-body-jsonl+ 7)
(define-ffi-constant +http-body-ndjson+ 8)
(define-ffi-constant +http-json-null+ 0)
(define-ffi-constant +http-json-bool+ 1)
(define-ffi-constant +http-json-i64+ 2)
(define-ffi-constant +http-json-u64+ 3)
(define-ffi-constant +http-json-f64+ 4)
(define-ffi-constant +http-json-string+ 5)
(define-ffi-constant +http-json-array+ 6)
(define-ffi-constant +http-json-object+ 7)
(define-ffi-constant +http-websocket-message-text+ 1)
(define-ffi-constant +http-websocket-message-binary+ 2)
(define-ffi-constant +http-websocket-message-ping+ 3)
(define-ffi-constant +http-websocket-message-pong+ 4)
(define-ffi-constant +http-websocket-message-close+ 5)
(define-ffi-constant +http-websocket-message-error+ 6)

(define-ffi-constant +http-trace-record-event+ 1)
(define-ffi-constant +http-trace-record-span-new+ 2)
(define-ffi-constant +http-trace-record-span-record+ 3)
(define-ffi-constant +http-trace-record-span-follows-from+ 4)
(define-ffi-constant +http-trace-record-span-enter+ 5)
(define-ffi-constant +http-trace-record-span-exit+ 6)
(define-ffi-constant +http-trace-record-span-close+ 7)

(define-ffi-constant +http-trace-level-trace+ 1)
(define-ffi-constant +http-trace-level-debug+ 2)
(define-ffi-constant +http-trace-level-info+ 3)
(define-ffi-constant +http-trace-level-warn+ 4)
(define-ffi-constant +http-trace-level-error+ 5)

(define-ffi-constant +http-trace-value-null+ 0)
(define-ffi-constant +http-trace-value-bool+ 1)
(define-ffi-constant +http-trace-value-i64+ 2)
(define-ffi-constant +http-trace-value-u64+ 3)
(define-ffi-constant +http-trace-value-i128+ 4)
(define-ffi-constant +http-trace-value-u128+ 5)
(define-ffi-constant +http-trace-value-f64+ 6)
(define-ffi-constant +http-trace-value-string+ 7)
(define-ffi-constant +http-trace-value-bytes+ 8)
(define-ffi-constant +http-trace-value-debug+ 9)
(define-ffi-constant +http-trace-value-error+ 10)
(define-ffi-constant +http-trace-value-array+ 11)
(define-ffi-constant +http-trace-value-object+ 12)

(define-ffi-constant +http-trace-overflow-drop-newest+ 1)
(define-ffi-constant +http-trace-overflow-drop-oldest+ 2)
(define-ffi-constant +http-trace-overflow-block+ 3)

(define-ffi-constant +http-trace-fmt-off+ 0)
(define-ffi-constant +http-trace-fmt-full+ 1)
(define-ffi-constant +http-trace-fmt-compact+ 2)
(define-ffi-constant +http-trace-fmt-pretty+ 3)
(define-ffi-constant +http-trace-fmt-json+ 4)

(define-ffi-constant +http-trace-fmt-output-stderr+ 1)
(define-ffi-constant +http-trace-fmt-output-queue+ 2)
(define-ffi-constant +http-trace-fmt-output-both+ 3)

(define-ffi-constant +http-trace-capture-events+ (ash 1 0))
(define-ffi-constant +http-trace-capture-span-new+ (ash 1 1))
(define-ffi-constant +http-trace-capture-span-record+ (ash 1 2))
(define-ffi-constant +http-trace-capture-follows-from+ (ash 1 3))
(define-ffi-constant +http-trace-capture-enter+ (ash 1 4))
(define-ffi-constant +http-trace-capture-exit+ (ash 1 5))
(define-ffi-constant +http-trace-capture-close+ (ash 1 6))
(define-ffi-constant +http-trace-capture-all+
  (logior +http-trace-capture-events+
          +http-trace-capture-span-new+
          +http-trace-capture-span-record+
          +http-trace-capture-follows-from+
          +http-trace-capture-enter+
          +http-trace-capture-exit+
          +http-trace-capture-close+))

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

(cffi:defcstruct http-trace-value
  (kind :uint8)
  (bool-value :uint8)
  (i64-value :int64)
  (u64-value :uint64)
  (i128-high :uint64)
  (i128-low :uint64)
  (u128-high :uint64)
  (u128-low :uint64)
  (f64-value :double)
  (bytes (:struct byte-slice))
  (elements :pointer)
  (element-count :size)
  (members :pointer)
  (member-count :size))

(cffi:defcstruct http-trace-field
  (name (:struct byte-slice))
  (value (:struct http-trace-value)))

(cffi:defcstruct http-trace-record
  (record-id :uint64)
  (record-kind :uint8)
  (level :uint8)
  (unix-time-nanos :uint64)
  (monotonic-nanos :uint64)
  (elapsed-nanos :uint64)
  (thread-id :uint64)
  (thread-name (:struct byte-slice))
  (target (:struct byte-slice))
  (name (:struct byte-slice))
  (module-path (:struct byte-slice))
  (file (:struct byte-slice))
  (line :uint32)
  (span-id :uint64)
  (parent-span-id :uint64)
  (follows-span-id :uint64)
  (fields :pointer)
  (field-count :size)
  (current-spans :pointer)
  (current-span-count :size))

(cffi:defcstruct http-trace-owned-record
  (record (:struct http-trace-record))
  (owner :pointer))

(cffi:defcstruct http-trace-config
  (filter (:struct byte-slice))
  (env-var (:struct byte-slice))
  (regex :uint8)
  (capacity :size)
  (overflow-policy :uint8)
  (capture-mask :uint64)
  (include-current-spans :uint8)
  (fmt-mode :uint8)
  (fmt-output :uint8))

(cffi:defcstruct http-trace-state
  (installed :uint8)
  (running :uint8)
  (queued-records :size)
  (capacity :size)
  (overflow-policy :uint8)
  (fmt-mode :uint8)
  (fmt-output :uint8)
  (total-records :uint64)
  (dropped-records :uint64)
  (dropped-newest :uint64)
  (dropped-oldest :uint64))

(cffi:defcstruct http-trace-emit-event
  (level :uint8)
  (target (:struct byte-slice))
  (name (:struct byte-slice))
  (parent-span-id :uint64)
  (fields :pointer)
  (field-count :size))

(cffi:defcstruct http-trace-emit-span
  (level :uint8)
  (target (:struct byte-slice))
  (name (:struct byte-slice))
  (parent-span-id :uint64)
  (follows-span-id :uint64)
  (fields :pointer)
  (field-count :size))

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
  (json-owned-value-size :size)
  (trace-value-size :size)
  (trace-field-size :size)
  (trace-record-size :size)
  (trace-owned-record-size :size)
  (trace-config-size :size)
  (trace-state-size :size)
  (trace-emit-event-size :size)
  (trace-emit-span-size :size))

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
  (trace-span-id :uint64)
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
(cffi:defcfun ("http_tracing_install" %http-tracing-install) :int32 (config :pointer))
(cffi:defcfun ("http_tracing_configure" %http-tracing-configure) :int32 (config :pointer))
(cffi:defcfun ("http_tracing_stop" %http-tracing-stop) :int32)
(cffi:defcfun ("http_tracing_state" %http-tracing-state) :int32 (out :pointer))
(cffi:defcfun ("http_tracing_set_filter" %http-tracing-set-filter) :int32 (filter :pointer) (regex :uint8))
(cffi:defcfun ("http_trace_poll" %http-trace-poll) :int32 (out :pointer))
(cffi:defcfun ("http_trace_wait" %http-trace-wait) :int32 (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_trace_output_poll" %http-trace-output-poll) :int32 (out :pointer))
(cffi:defcfun ("http_trace_output_wait" %http-trace-output-wait) :int32 (timeout-ms :uint64) (out :pointer))
(cffi:defcfun ("http_trace_output_free" %http-trace-output-free) :void (output :pointer))
(cffi:defcfun ("http_trace_record_free" %http-trace-record-free) :void (record :pointer))
(cffi:defcfun ("http_trace_event" %http-trace-event) :int32 (event :pointer))
(cffi:defcfun ("http_trace_span_new" %http-trace-span-new) :int32 (span :pointer) (out-span :pointer))
(cffi:defcfun ("http_trace_span_id" %http-trace-span-id) :int32 (span :pointer) (out-span-id :pointer))
(cffi:defcfun ("http_trace_span_record" %http-trace-span-record) :int32 (span :pointer) (fields :pointer) (field-count :size))
(cffi:defcfun ("http_trace_span_enter" %http-trace-span-enter) :int32 (span :pointer) (out-entry :pointer))
(cffi:defcfun ("http_trace_span_exit" %http-trace-span-exit) :int32 (entry :pointer))
(cffi:defcfun ("http_trace_span_close" %http-trace-span-close) :int32 (span :pointer))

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
    (json-owned-value-size http-json-owned-value)
    (trace-value-size http-trace-value)
    (trace-field-size http-trace-field)
    (trace-record-size http-trace-record)
    (trace-owned-record-size http-trace-owned-record)
    (trace-config-size http-trace-config)
    (trace-state-size http-trace-state)
    (trace-emit-event-size http-trace-emit-event)
    (trace-emit-span-size http-trace-emit-span)))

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
        :json-owned-value-size (%http-abi-slot info 'json-owned-value-size)
        :trace-value-size (%http-abi-slot info 'trace-value-size)
        :trace-field-size (%http-abi-slot info 'trace-field-size)
        :trace-record-size (%http-abi-slot info 'trace-record-size)
        :trace-owned-record-size (%http-abi-slot info 'trace-owned-record-size)
        :trace-config-size (%http-abi-slot info 'trace-config-size)
        :trace-state-size (%http-abi-slot info 'trace-state-size)
        :trace-emit-event-size (%http-abi-slot info 'trace-emit-event-size)
        :trace-emit-span-size (%http-abi-slot info 'trace-emit-span-size)))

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

(defun ensure-http-library ()
  (if *http-library*
      (check-http-abi)
      (load-http-library))
  *http-library*)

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

(define-ffi-constant +json-i64-min+ (- (ash 1 63)))
(define-ffi-constant +json-i64-max+ (1- (ash 1 63)))
(define-ffi-constant +json-u64-max+ (1- (ash 1 64)))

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

(defun %trace-record-kind-key (kind)
  (case kind
    (#.+http-trace-record-event+ :event)
    (#.+http-trace-record-span-new+ :span-new)
    (#.+http-trace-record-span-record+ :span-record)
    (#.+http-trace-record-span-follows-from+ :span-follows-from)
    (#.+http-trace-record-span-enter+ :span-enter)
    (#.+http-trace-record-span-exit+ :span-exit)
    (#.+http-trace-record-span-close+ :span-close)
    (t :unknown)))

(defun %trace-level-key (level)
  (case level
    (#.+http-trace-level-trace+ :trace)
    (#.+http-trace-level-debug+ :debug)
    (#.+http-trace-level-info+ :info)
    (#.+http-trace-level-warn+ :warn)
    (#.+http-trace-level-error+ :error)
    (t :unknown)))

(defun %trace-level-code (level)
  (ecase level
    (:trace +http-trace-level-trace+)
    (:debug +http-trace-level-debug+)
    (:info +http-trace-level-info+)
    (:warn +http-trace-level-warn+)
    (:error +http-trace-level-error+)))

(defun %trace-overflow-policy-code (policy)
  (ecase policy
    (:drop-newest +http-trace-overflow-drop-newest+)
    (:drop-oldest +http-trace-overflow-drop-oldest+)
    (:block +http-trace-overflow-block+)))

(defun %trace-fmt-mode-code (mode)
  (ecase (or mode :off)
    (:off +http-trace-fmt-off+)
    (:full +http-trace-fmt-full+)
    (:compact +http-trace-fmt-compact+)
    (:pretty +http-trace-fmt-pretty+)
    (:json +http-trace-fmt-json+)))

(defun %trace-fmt-mode-key (mode)
  (case mode
    (#.+http-trace-fmt-off+ :off)
    (#.+http-trace-fmt-full+ :full)
    (#.+http-trace-fmt-compact+ :compact)
    (#.+http-trace-fmt-pretty+ :pretty)
    (#.+http-trace-fmt-json+ :json)
    (t :unknown)))

(defun %trace-fmt-output-code (output)
  (ecase (or output :stderr)
    (:stderr +http-trace-fmt-output-stderr+)
    (:queue +http-trace-fmt-output-queue+)
    (:both +http-trace-fmt-output-both+)))

(defun %trace-fmt-output-key (output)
  (case output
    (#.+http-trace-fmt-output-stderr+ :stderr)
    (#.+http-trace-fmt-output-queue+ :queue)
    (#.+http-trace-fmt-output-both+ :both)
    (t :unknown)))

(defun %trace-capture-mask (capture)
  (cond
    ((or (null capture) (eq capture :all)) +http-trace-capture-all+)
    ((eq capture :none) 0)
    ((integerp capture) capture)
    (t (loop for item in capture
             sum (ecase item
                   (:events +http-trace-capture-events+)
                   (:spans (logior +http-trace-capture-span-new+
                                    +http-trace-capture-span-record+
                                    +http-trace-capture-follows-from+
                                    +http-trace-capture-enter+
                                    +http-trace-capture-exit+
                                    +http-trace-capture-close+))
                   (:span-new +http-trace-capture-span-new+)
                   (:span-record +http-trace-capture-span-record+)
                   (:follows-from +http-trace-capture-follows-from+)
                   (:enter +http-trace-capture-enter+)
                   (:exit +http-trace-capture-exit+)
                   (:close +http-trace-capture-close+))))))

(defun %u128 (high low)
  (+ (ash high 64) low))

(defun %i128 (high low)
  (let ((value (%u128 high low)))
    (if (>= value (ash 1 127))
        (- value (ash 1 128))
        value)))

(defun %http-trace-value->lisp (value)
  (let ((kind (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind)))
    (cond
      ((= kind +http-trace-value-null+) :null)
      ((= kind +http-trace-value-bool+)
       (not (zerop (cffi:foreign-slot-value value '(:struct http-trace-value) 'bool-value))))
      ((= kind +http-trace-value-i64+)
       (cffi:foreign-slot-value value '(:struct http-trace-value) 'i64-value))
      ((= kind +http-trace-value-u64+)
       (cffi:foreign-slot-value value '(:struct http-trace-value) 'u64-value))
      ((= kind +http-trace-value-i128+)
       (%i128 (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-high)
              (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-low)))
      ((= kind +http-trace-value-u128+)
       (%u128 (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-high)
              (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-low)))
      ((= kind +http-trace-value-f64+)
       (cffi:foreign-slot-value value '(:struct http-trace-value) 'f64-value))
      ((or (= kind +http-trace-value-string+)
           (= kind +http-trace-value-debug+)
           (= kind +http-trace-value-error+))
       (%byte-slice->string (cffi:foreign-slot-pointer value '(:struct http-trace-value) 'bytes)))
      ((= kind +http-trace-value-bytes+)
       (let* ((slice (cffi:foreign-slot-pointer value '(:struct http-trace-value) 'bytes))
              (pointer (cffi:foreign-slot-value slice '(:struct byte-slice) 'ptr))
              (length (cffi:foreign-slot-value slice '(:struct byte-slice) 'len))
              (bytes (make-array length :element-type '(unsigned-byte 8))))
         (unless (or (cffi:null-pointer-p pointer) (zerop length))
           (loop for index below length
                 do (setf (aref bytes index) (cffi:mem-aref pointer :uchar index))))
         bytes))
      ((= kind +http-trace-value-array+)
       (let* ((count (cffi:foreign-slot-value value '(:struct http-trace-value) 'element-count))
              (elements (cffi:foreign-slot-value value '(:struct http-trace-value) 'elements))
              (values (make-array count)))
         (loop for index below count
               for element = (cffi:mem-aptr elements '(:struct http-trace-value) index)
               do (setf (aref values index) (%http-trace-value->lisp element)))
         values))
      ((= kind +http-trace-value-object+)
       (%copy-trace-fields (cffi:foreign-slot-value value '(:struct http-trace-value) 'members)
                           (cffi:foreign-slot-value value '(:struct http-trace-value) 'member-count)))
      (t (error 'http-library-error :message (format nil "Unknown trace ABI value kind: ~A" kind))))))

(defun %copy-trace-fields (pointer count)
  (let ((fields (make-hash-table :test 'equal)))
    (loop for index below count
          for field = (cffi:mem-aptr pointer '(:struct http-trace-field) index)
          for name = (%byte-slice->string (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'name))
          for value = (%http-trace-value->lisp (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'value))
          do (setf (gethash name fields) value))
    fields))

(defun trace-record->hash-table (owned-record)
  (let* ((record (cffi:foreign-slot-pointer owned-record '(:struct http-trace-owned-record) 'record))
         (field-pointer (cffi:foreign-slot-value record '(:struct http-trace-record) 'fields))
         (field-count (cffi:foreign-slot-value record '(:struct http-trace-record) 'field-count))
         (span-pointer (cffi:foreign-slot-value record '(:struct http-trace-record) 'current-spans))
         (span-count (cffi:foreign-slot-value record '(:struct http-trace-record) 'current-span-count))
         (spans (make-array span-count))
         (map (make-hash-table :test 'eq)))
    (loop for index below span-count
          do (setf (aref spans index) (cffi:mem-aref span-pointer :uint64 index)))
    (setf (gethash :record-id map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'record-id)
          (gethash :kind map) (%trace-record-kind-key (cffi:foreign-slot-value record '(:struct http-trace-record) 'record-kind))
          (gethash :level map) (%trace-level-key (cffi:foreign-slot-value record '(:struct http-trace-record) 'level))
          (gethash :unix-time-nanos map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'unix-time-nanos)
          (gethash :monotonic-nanos map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'monotonic-nanos)
          (gethash :elapsed-nanos map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'elapsed-nanos)
          (gethash :thread-id map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'thread-id)
          (gethash :thread-name map) (%byte-slice->string (cffi:foreign-slot-pointer record '(:struct http-trace-record) 'thread-name))
          (gethash :target map) (%byte-slice->string (cffi:foreign-slot-pointer record '(:struct http-trace-record) 'target))
          (gethash :name map) (%byte-slice->string (cffi:foreign-slot-pointer record '(:struct http-trace-record) 'name))
          (gethash :module-path map) (%byte-slice->string (cffi:foreign-slot-pointer record '(:struct http-trace-record) 'module-path))
          (gethash :file map) (%byte-slice->string (cffi:foreign-slot-pointer record '(:struct http-trace-record) 'file))
          (gethash :line map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'line)
          (gethash :span-id map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'span-id)
          (gethash :parent-span-id map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'parent-span-id)
          (gethash :follows-span-id map) (cffi:foreign-slot-value record '(:struct http-trace-record) 'follows-span-id)
          (gethash :fields map) (%copy-trace-fields field-pointer field-count)
          (gethash :current-spans map) spans)
    map))

(define-ffi-constant +trace-i64-min+ (- (ash 1 63)))
(define-ffi-constant +trace-i64-max+ (1- (ash 1 63)))
(define-ffi-constant +trace-u64-max+ (1- (ash 1 64)))
(define-ffi-constant +trace-i128-min+ (- (ash 1 127)))
(define-ffi-constant +trace-i128-max+ (1- (ash 1 127)))
(define-ffi-constant +trace-u128-max+ (1- (ash 1 128)))

(defun %clear-trace-value (value)
  (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-null+
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'bool-value) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'i64-value) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'u64-value) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-high) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-low) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-high) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-low) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'f64-value) 0d0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'elements) (cffi:null-pointer)
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'element-count) 0
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'members) (cffi:null-pointer)
        (cffi:foreign-slot-value value '(:struct http-trace-value) 'member-count) 0)
  (%set-byte-slice-bytes (cffi:foreign-slot-pointer value '(:struct http-trace-value) 'bytes) #())
  value)

(defun %split-u128 (value)
  (values (ldb (byte 64 64) value)
          (ldb (byte 64 0) value)))

(defun %trace-object-key (key)
  (unless (stringp key)
    (error 'http-library-error :message "Trace object keys must be strings."))
  key)

(defun %fill-trace-array (value elements count element-at)
  (declare (ignore elements))
  (let ((element-pointer (if (zerop count)
                             (cffi:null-pointer)
                             (cffi:foreign-alloc '(:struct http-trace-value) :count count))))
    (unless (zerop count)
      (push element-pointer *ffi-array-pointers*)
      (loop for index below count
            for element-value = (cffi:mem-aptr element-pointer '(:struct http-trace-value) index)
            do (%fill-trace-value (funcall element-at index) element-value)))
    (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-array+
          (cffi:foreign-slot-value value '(:struct http-trace-value) 'elements) element-pointer
          (cffi:foreign-slot-value value '(:struct http-trace-value) 'element-count) count)))

(defun %fill-trace-object (value table)
  (let* ((count (hash-table-count table))
         (field-pointer (if (zerop count)
                            (cffi:null-pointer)
                            (cffi:foreign-alloc '(:struct http-trace-field) :count count))))
    (unless (zerop count)
      (push field-pointer *ffi-array-pointers*)
      (let ((index 0))
        (maphash (lambda (key field-value)
                   (let ((field (cffi:mem-aptr field-pointer '(:struct http-trace-field) index)))
                     (%set-byte-slice (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'name)
                                      (%trace-object-key key))
                     (%fill-trace-value field-value (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'value))
                     (incf index)))
                 table)))
    (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-object+
          (cffi:foreign-slot-value value '(:struct http-trace-value) 'members) field-pointer
          (cffi:foreign-slot-value value '(:struct http-trace-value) 'member-count) count)))

(defun %fill-trace-value (lisp-value value)
  (%clear-trace-value value)
  (cond
    ((eq lisp-value :null)
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-null+))
    ((eq lisp-value t)
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-bool+
           (cffi:foreign-slot-value value '(:struct http-trace-value) 'bool-value) 1))
    ((null lisp-value)
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-bool+))
    ((integerp lisp-value)
     (cond
       ((<= +trace-i64-min+ lisp-value +trace-i64-max+)
        (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-i64+
              (cffi:foreign-slot-value value '(:struct http-trace-value) 'i64-value) lisp-value))
       ((<= 0 lisp-value +trace-u64-max+)
        (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-u64+
              (cffi:foreign-slot-value value '(:struct http-trace-value) 'u64-value) lisp-value))
       ((<= +trace-i128-min+ lisp-value +trace-i128-max+)
        (let ((unsigned (if (minusp lisp-value) (+ lisp-value (ash 1 128)) lisp-value)))
          (multiple-value-bind (high low) (%split-u128 unsigned)
            (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-i128+
                  (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-high) high
                  (cffi:foreign-slot-value value '(:struct http-trace-value) 'i128-low) low))))
       ((<= 0 lisp-value +trace-u128-max+)
        (multiple-value-bind (high low) (%split-u128 lisp-value)
          (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-u128+
                (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-high) high
                (cffi:foreign-slot-value value '(:struct http-trace-value) 'u128-low) low)))
       (t (error 'http-library-error :message "Trace integers must fit in signed or unsigned 128-bit range."))))
    ((floatp lisp-value)
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-f64+
           (cffi:foreign-slot-value value '(:struct http-trace-value) 'f64-value) (coerce lisp-value 'double-float)))
    ((stringp lisp-value)
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-string+)
     (%set-byte-slice (cffi:foreign-slot-pointer value '(:struct http-trace-value) 'bytes) lisp-value))
    ((typep lisp-value '(vector (unsigned-byte 8)))
     (setf (cffi:foreign-slot-value value '(:struct http-trace-value) 'kind) +http-trace-value-bytes+)
     (%set-byte-slice-bytes (cffi:foreign-slot-pointer value '(:struct http-trace-value) 'bytes) lisp-value))
    ((hash-table-p lisp-value)
     (%fill-trace-object value lisp-value))
    ((vectorp lisp-value)
     (%fill-trace-array value lisp-value (length lisp-value) (lambda (index) (aref lisp-value index))))
    ((consp lisp-value)
     (%fill-trace-array value lisp-value (%proper-list-length lisp-value) (lambda (index) (nth index lisp-value))))
    (t (error 'http-library-error :message (format nil "Unsupported trace value: ~S" lisp-value))))
  value)

(defun %trace-field-name (name)
  (etypecase name
    (string name)
    (keyword (string-downcase (symbol-name name)))
    (symbol (string-downcase (symbol-name name)))))

(defun %trace-field-pairs (fields)
  (cond
    ((null fields) nil)
    ((hash-table-p fields)
     (let (pairs)
       (maphash (lambda (key value)
                  (push (cons (%trace-field-name key) value) pairs))
                fields)
       (nreverse pairs)))
    ((and (listp fields) (every #'consp fields))
     (mapcar (lambda (pair) (cons (%trace-field-name (car pair)) (cdr pair))) fields))
    ((listp fields)
     (loop for (name value) on fields by #'cddr
           collect (cons (%trace-field-name name) value)))
    (t (error 'http-library-error :message "Trace fields must be a hash table, plist, or alist."))))

(defun trace-fields (&rest pairs)
  (let ((fields (make-hash-table :test 'equal)))
    (loop for (name value) on pairs by #'cddr
          do (setf (gethash (%trace-field-name name) fields) value))
    fields))

(defun %fill-trace-fields (fields)
  (let* ((pairs (%trace-field-pairs fields))
         (count (length pairs))
         (field-pointer (if (zerop count)
                            (cffi:null-pointer)
                            (cffi:foreign-alloc '(:struct http-trace-field) :count count))))
    (unless (zerop count)
      (push field-pointer *ffi-array-pointers*)
      (loop for (name . value) in pairs
            for index from 0
            for field = (cffi:mem-aptr field-pointer '(:struct http-trace-field) index)
            do (progn
                 (%set-byte-slice (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'name) name)
                 (%fill-trace-value value (cffi:foreign-slot-pointer field '(:struct http-trace-field) 'value)))))
    (values field-pointer count)))

(defun %call-with-trace-field-array (fields thunk)
  (let ((*ffi-string-pointers* nil)
        (*ffi-buffer-pointers* nil)
        (*ffi-array-pointers* nil))
    (unwind-protect
         (multiple-value-bind (field-pointer field-count) (%fill-trace-fields fields)
           (funcall thunk field-pointer field-count))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer))
      (dolist (pointer *ffi-buffer-pointers*) (cffi:foreign-free pointer))
      (dolist (pointer *ffi-array-pointers*) (cffi:foreign-free pointer)))))

(defun ffi-tracing-install (&key (filter "info") env-var regex (capacity 16384) (overflow-policy :drop-newest) (capture :all) include-current-spans fmt (fmt-output :stderr))
  (ensure-http-library)
  (let ((*ffi-string-pointers* nil))
    (unwind-protect
         (cffi:with-foreign-object (config '(:struct http-trace-config))
           (%set-byte-slice (cffi:foreign-slot-pointer config '(:struct http-trace-config) 'filter) (or filter ""))
           (%set-byte-slice (cffi:foreign-slot-pointer config '(:struct http-trace-config) 'env-var) (or env-var ""))
           (setf (cffi:foreign-slot-value config '(:struct http-trace-config) 'regex) (if regex 1 0)
                 (cffi:foreign-slot-value config '(:struct http-trace-config) 'capacity) capacity
                  (cffi:foreign-slot-value config '(:struct http-trace-config) 'overflow-policy) (%trace-overflow-policy-code overflow-policy)
                  (cffi:foreign-slot-value config '(:struct http-trace-config) 'capture-mask) (%trace-capture-mask capture)
                  (cffi:foreign-slot-value config '(:struct http-trace-config) 'include-current-spans) (if include-current-spans 1 0)
                  (cffi:foreign-slot-value config '(:struct http-trace-config) 'fmt-mode) (%trace-fmt-mode-code fmt)
                  (cffi:foreign-slot-value config '(:struct http-trace-config) 'fmt-output) (%trace-fmt-output-code fmt-output))
           (%ffi-check-http-code (%http-tracing-install config) "http_tracing_install"))
      (dolist (pointer *ffi-string-pointers*) (cffi:foreign-string-free pointer)))))

(defun ffi-tracing-stop ()
  (%ffi-check-http-code (%http-tracing-stop) "http_tracing_stop")
  nil)

(defun %trace-overflow-policy-key (code)
  (case code
    (#.+http-trace-overflow-drop-newest+ :drop-newest)
    (#.+http-trace-overflow-drop-oldest+ :drop-oldest)
    (#.+http-trace-overflow-block+ :block)
    (t :unknown)))

(defun ffi-tracing-state ()
  (ensure-http-library)
  (cffi:with-foreign-object (state '(:struct http-trace-state))
    (%ffi-check-http-code (%http-tracing-state state) "http_tracing_state")
    (list :installed-p (not (zerop (cffi:foreign-slot-value state '(:struct http-trace-state) 'installed)))
          :running-p (not (zerop (cffi:foreign-slot-value state '(:struct http-trace-state) 'running)))
          :queued-records (cffi:foreign-slot-value state '(:struct http-trace-state) 'queued-records)
          :capacity (cffi:foreign-slot-value state '(:struct http-trace-state) 'capacity)
          :overflow-policy (%trace-overflow-policy-key (cffi:foreign-slot-value state '(:struct http-trace-state) 'overflow-policy))
          :fmt (%trace-fmt-mode-key (cffi:foreign-slot-value state '(:struct http-trace-state) 'fmt-mode))
          :fmt-output (%trace-fmt-output-key (cffi:foreign-slot-value state '(:struct http-trace-state) 'fmt-output))
          :total-records (cffi:foreign-slot-value state '(:struct http-trace-state) 'total-records)
          :dropped-records (cffi:foreign-slot-value state '(:struct http-trace-state) 'dropped-records)
          :dropped-newest (cffi:foreign-slot-value state '(:struct http-trace-state) 'dropped-newest)
          :dropped-oldest (cffi:foreign-slot-value state '(:struct http-trace-state) 'dropped-oldest))))

(defun ffi-tracing-set-filter (filter &key regex)
  (ensure-http-library)
  (%with-byte-slice filter
    (lambda (slice)
      (%ffi-check-http-code (%http-tracing-set-filter slice (if regex 1 0)) "http_tracing_set_filter")))
  filter)

(defun %poll-or-wait-trace-record (wait timeout-ms)
  (ensure-http-library)
  (cffi:with-foreign-object (record '(:struct http-trace-owned-record))
    (let ((code (if wait (%http-trace-wait timeout-ms record) (%http-trace-poll record))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_trace_wait" "http_trace_poll"))
           (unwind-protect (trace-record->hash-table record)
             (%http-trace-record-free record)))))))

(defun ffi-trace-poll ()
  (%poll-or-wait-trace-record nil 0))

(defun ffi-trace-wait (timeout-ms)
  (%poll-or-wait-trace-record t timeout-ms))

(defun %poll-or-wait-trace-output (wait timeout-ms)
  (ensure-http-library)
  (cffi:with-foreign-object (output '(:struct owned-buffer))
    (let ((code (if wait
                    (%http-trace-output-wait timeout-ms output)
                    (%http-trace-output-poll output))))
      (cond
        ((= code +http-error-no-request+) nil)
        (t (%ffi-check-http-code code (if wait "http_trace_output_wait" "http_trace_output_poll"))
           (unwind-protect
                (%ffi-byte-vector-to-string (%owned-buffer->bytes output))
             (%http-trace-output-free output)))))))

(defun ffi-trace-output-poll ()
  (%poll-or-wait-trace-output nil 0))

(defun ffi-trace-output-wait (timeout-ms)
  (%poll-or-wait-trace-output t timeout-ms))

(defun ffi-trace-event (level name &key (target "http_lisp.lisp") parent-span-id fields)
  (ensure-http-library)
  (%call-with-trace-field-array
   fields
   (lambda (field-pointer field-count)
     (cffi:with-foreign-object (event '(:struct http-trace-emit-event))
       (%set-byte-slice (cffi:foreign-slot-pointer event '(:struct http-trace-emit-event) 'target) target)
       (%set-byte-slice (cffi:foreign-slot-pointer event '(:struct http-trace-emit-event) 'name) name)
       (setf (cffi:foreign-slot-value event '(:struct http-trace-emit-event) 'level) (%trace-level-code level)
             (cffi:foreign-slot-value event '(:struct http-trace-emit-event) 'parent-span-id) (or parent-span-id 0)
             (cffi:foreign-slot-value event '(:struct http-trace-emit-event) 'fields) field-pointer
             (cffi:foreign-slot-value event '(:struct http-trace-emit-event) 'field-count) field-count)
       (%ffi-check-http-code (%http-trace-event event) "http_trace_event"))))
  nil)

(defun ffi-trace-span-new (level name &key (target "http_lisp.lisp") parent-span-id follows-span-id fields)
  (ensure-http-library)
  (%call-with-trace-field-array
   fields
   (lambda (field-pointer field-count)
     (cffi:with-foreign-objects ((span '(:struct http-trace-emit-span)) (out :pointer))
       (%set-byte-slice (cffi:foreign-slot-pointer span '(:struct http-trace-emit-span) 'target) target)
       (%set-byte-slice (cffi:foreign-slot-pointer span '(:struct http-trace-emit-span) 'name) name)
       (setf (cffi:foreign-slot-value span '(:struct http-trace-emit-span) 'level) (%trace-level-code level)
             (cffi:foreign-slot-value span '(:struct http-trace-emit-span) 'parent-span-id) (or parent-span-id 0)
             (cffi:foreign-slot-value span '(:struct http-trace-emit-span) 'follows-span-id) (or follows-span-id 0)
             (cffi:foreign-slot-value span '(:struct http-trace-emit-span) 'fields) field-pointer
             (cffi:foreign-slot-value span '(:struct http-trace-emit-span) 'field-count) field-count)
       (%ffi-check-http-code (%http-trace-span-new span out) "http_trace_span_new")
       (cffi:mem-ref out :pointer)))))

(defun ffi-trace-span-id (span-pointer)
  (cffi:with-foreign-object (span-id :uint64)
    (%ffi-check-http-code (%http-trace-span-id span-pointer span-id) "http_trace_span_id")
    (cffi:mem-ref span-id :uint64)))

(defun ffi-trace-span-record (span-pointer fields)
  (%call-with-trace-field-array
   fields
   (lambda (field-pointer field-count)
     (%ffi-check-http-code (%http-trace-span-record span-pointer field-pointer field-count) "http_trace_span_record")))
  span-pointer)

(defun ffi-trace-span-enter (span-pointer)
  (cffi:with-foreign-object (out :pointer)
    (%ffi-check-http-code (%http-trace-span-enter span-pointer out) "http_trace_span_enter")
    (cffi:mem-ref out :pointer)))

(defun ffi-trace-span-exit (entry-pointer)
  (%ffi-check-http-code (%http-trace-span-exit entry-pointer) "http_trace_span_exit")
  nil)

(defun ffi-trace-span-close (span-pointer)
  (%ffi-check-http-code (%http-trace-span-close span-pointer) "http_trace_span_close")
  nil)

(defun ffi-server-new ()
  (ensure-http-library)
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
          :trace-span-id (cffi:foreign-slot-value event '(:struct http-request-event) 'trace-span-id)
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
  (ensure-http-library)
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
  (ensure-http-library)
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
