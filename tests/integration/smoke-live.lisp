;;;; Live integration smoke checks for the local HTTP Lisp bridge.

(in-package #:http-lisp-tests)

(defun project-root ()
  (asdf:system-source-directory :axum_cl))

(defun project-path (relative-path)
  (merge-pathnames relative-path (project-root)))

(defun smoke-check (name condition &optional detail)
  (unless condition
    (error "Smoke check ~A failed~@[ (~A)~]." name detail))
  (format t "~&~A=ok~%" name))

(defun byte-vector-to-string (vector)
  (coerce (loop for octet across vector collect (code-char octet)) 'string))

(defun ensure-test-tls-files ()
  (let* ((directory (project-path "tests/tmp/"))
         (cert-path (merge-pathnames "http-lisp-cert.pem" directory))
         (key-path (merge-pathnames "http-lisp-key.pem" directory)))
    (uiop:ensure-all-directories-exist (list directory))
    (unless (and (probe-file cert-path) (probe-file key-path))
      (uiop:run-program
       (list "openssl" "req" "-x509" "-newkey" "rsa:2048" "-nodes"
             "-keyout" (namestring key-path)
             "-out" (namestring cert-path)
             "-days" "1"
             "-subj" "/CN=localhost")
       :output :string
       :error-output :string))
    (values (namestring cert-path) (namestring key-path))))

(defun stream-string (stream-id &key (timeout-ms 5000))
  (with-output-to-string (out)
    (loop for chunk = (stream-wait stream-id :timeout-ms timeout-ms)
          do (cond
               ((null chunk) (error "Timed out waiting for stream ~A." stream-id))
               ((eq chunk :end) (return))
               ((eq chunk :cancelled) (error "Stream ~A was cancelled." stream-id))
               ((typep chunk '(vector (unsigned-byte 8)))
                (write-string (byte-vector-to-string chunk) out))
               (t (error "Unexpected stream chunk ~S." chunk))))))

(defun body-string (body)
  (cond
    ((null body) "")
    ((stringp body) body)
    ((typep body '(vector (unsigned-byte 8))) (byte-vector-to-string body))
    ((http-lisp::stream-body-p body)
     (stream-string (http-lisp::stream-body-stream-id body)))
    (t (princ-to-string body))))

(defun response-body-string (response)
  (body-string (gethash :body response)))

(defun make-headers (&rest pairs)
  (let ((headers (make-hash-table :test 'equal)))
    (loop for (name value) on pairs by #'cddr
          do (setf (gethash (string-downcase (string name)) headers) value))
    headers))

(defun json-object (&rest pairs)
  (let ((object (make-hash-table :test 'equal)))
    (loop for (name value) on pairs by #'cddr
          do (setf (gethash name object) value))
    object))

(defun json-array (&rest values)
  (coerce values 'vector))

(defun make-dispatcher (server)
  (let ((stopped nil)
        (error nil))
    (values
     (bt:make-thread
      (lambda ()
        (loop until stopped
              do (handler-case
                     (handle-next-request server :timeout-ms 100)
                   (condition (condition)
                     (setf error condition)
                     (setf stopped t)))))
      :name "http-lisp-smoke-dispatcher")
     (lambda ()
       (setf stopped t))
     (lambda () error))))

(defun join-dispatcher (thread stop-fn error-fn)
  (funcall stop-fn)
  (bt:join-thread thread)
  (let ((error (funcall error-fn)))
    (when error
      (error error))))

(defun request-url (port path)
  (format nil "http://127.0.0.1:~A~A" port path))

(defun await-response (client method url &key headers body (json nil json-supplied-p) (cbor nil cbor-supplied-p) (messagepack nil messagepack-supplied-p) (jsonl nil jsonl-supplied-p) (ndjson nil ndjson-supplied-p) (response-body-mode :buffer))
  (cond
    (json-supplied-p
     (client-request-start client method url :headers headers :json json :response-body-mode response-body-mode :timeout-ms 5000))
    (cbor-supplied-p
     (client-request-start client method url :headers headers :cbor cbor :response-body-mode response-body-mode :timeout-ms 5000))
    (messagepack-supplied-p
     (client-request-start client method url :headers headers :messagepack messagepack :response-body-mode response-body-mode :timeout-ms 5000))
    (jsonl-supplied-p
     (client-request-start client method url :headers headers :jsonl jsonl :response-body-mode response-body-mode :timeout-ms 5000))
    (ndjson-supplied-p
     (client-request-start client method url :headers headers :ndjson ndjson :response-body-mode response-body-mode :timeout-ms 5000))
    (t
     (client-request-start client method url :headers headers :body body :response-body-mode response-body-mode :timeout-ms 5000)))
   (wait-completion client :timeout-ms 5000))

(defun drain-trace-records ()
  (loop while (poll-trace-record)))

(defun drain-trace-output ()
  (loop while (poll-trace-output)))

(defun wait-trace-name (name &key (timeout-ms 5000))
  (let ((deadline (+ (get-internal-real-time)
                     (ceiling (* timeout-ms internal-time-units-per-second) 1000))))
    (loop for record = (wait-trace-record :timeout-ms 100)
          when (and record (string= (gethash :name record) name))
            return record
          when (> (get-internal-real-time) deadline)
            do (return nil))))

(defun run-tracing-smoke ()
  (let* ((port 39086)
         (server nil)
         (client nil))
    (unwind-protect
         (progn
            (start-tracing :filter "trace" :capacity 4096 :include-current-spans t :fmt :compact :fmt-output :queue)
            (drain-trace-output)
            (trace-event :info "lisp.fmt-output" :target "http_lisp.tests")
            (let ((output (wait-trace-output :timeout-ms 1000)))
              (smoke-check "tracing-fmt-output"
                           (and output (search "lisp.fmt-output" output))))
            (start-tracing :filter "trace" :capacity 4096 :capture :none :fmt :off :fmt-output :queue)
            (drain-trace-records)
            (trace-event :info "lisp.capture.none" :target "http_lisp.tests")
            (smoke-check "tracing-capture-none" (null (wait-trace-record :timeout-ms 100)))
            (start-tracing :filter "trace" :capacity 4096 :include-current-spans t :fmt :off :fmt-output :queue)
            (smoke-check "tracing-fmt-state" (eq (getf (tracing-state) :fmt) :off))
            (drain-trace-records)
           (trace-event :info "lisp.structured"
                        :target "http_lisp.tests"
                        :fields (trace-fields "answer" 42
                                              "nested" (trace-fields "ok" t)
                                              "items" (json-array "a" "b")))
           (let* ((record (wait-trace-name "lisp.structured"))
                  (fields (and record (gethash :fields record)))
                  (nested (and fields (gethash "nested" fields))))
             (smoke-check "tracing-lisp-event"
                          (and record
                               (eq (gethash :kind record) :event)
                               (= (gethash "answer" fields) 42)
                               (eq (gethash "ok" nested) t))))
            (with-trace-span ("lisp.span.smoke" :level :info :target "http_lisp.tests"
                                                :fields (trace-fields "kind" "smoke"))
              (trace-event :info "lisp.inside-span" :target "http_lisp.tests"))
            (let ((record (wait-trace-name "lisp.span.smoke")))
              (smoke-check "tracing-lisp-span" (and record (eq (gethash :kind record) :span-new))))
            (let ((outer-current-span-id nil))
              (with-trace-span ("lisp.nested.outer" :level :info :target "http_lisp.tests")
                (setf outer-current-span-id (current-trace-span-id))
                (with-trace-span ("lisp.nested.inner" :level :info :target "http_lisp.tests")
                  (trace-current-span-record (trace-fields "depth" 2))
                  (trace-event :info "lisp.nested.event" :target "http_lisp.tests")))
              (let ((outer (wait-trace-name "lisp.nested.outer"))
                    (inner (wait-trace-name "lisp.nested.inner"))
                    (event (wait-trace-name "lisp.nested.event")))
                (smoke-check "tracing-current-span-api"
                             (and outer outer-current-span-id
                                  (= outer-current-span-id (gethash :span-id outer))))
                (smoke-check "tracing-nested-span-parent"
                             (and outer inner
                                  (= (gethash :parent-span-id inner)
                                     (gethash :span-id outer))))
                (smoke-check "tracing-nested-event-parent"
                             (and inner event
                                  (= (gethash :parent-span-id event)
                                     (gethash :span-id inner))))))
            (setf server
                  (start-server
                   :bind (format nil "127.0.0.1:~A" port)
                   :routes
                   (list
                    (route :get "/trace"
                           (lambda (request)
                             (with-current-trace-span (gethash :trace-span-id request)
                               (trace-event :info "handler.trace"
                                            :target "http_lisp.tests"
                                            :fields (trace-fields "request_id" (gethash :request-id request)))
                               (make-response :body "trace-ok")))
                           :name :trace))))
           (setf client (make-client))
           (sleep 0.2)
           (let ((response (await-response client :get (request-url port "/trace"))))
             (smoke-check "tracing-http-response" (string= (response-body-string response) "trace-ok")))
            (let* ((record (wait-trace-name "http.request.received"))
                   (current-spans (and record (gethash :current-spans record))))
              (smoke-check "tracing-rust-request" (not (null record)))
              (smoke-check "tracing-current-spans"
                           (and (vectorp current-spans)
                                (plusp (length current-spans))
                                (= (gethash :parent-span-id record)
                                   (aref current-spans (1- (length current-spans)))))))
            (let ((record (wait-trace-name "handler.trace")))
             (smoke-check "tracing-lisp-parent"
                          (and record (plusp (gethash :parent-span-id record))))))
      (when client
        (free-client client))
      (when server
        (stop-server server)
        (free-server server))
      (stop-tracing))))

(defun run-http1-smoke ()
  (let* ((port 39080)
         (server nil)
         (client nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                  (start-server
                   :bind (format nil "127.0.0.1:~A" port)
                   :auto-dispatch nil
                   :stream-request-bodies t
                  :routes
                  (list
                   (route :get "/hello"
                          (lambda (request)
                            (declare (ignore request))
                            (make-response :body "hello"))
                          :name :hello)
                   (route :post "/upload"
                          (lambda (request)
                            (make-response :body (format nil "upload:~A"
                                                         (body-string (request-body request)))))
                          :name :upload)
                   (route :get "/download"
                          (lambda (request)
                            (declare (ignore request))
                            (let ((stream-id (make-http-stream)))
                              (bt:make-thread
                               (lambda ()
                                 (stream-write stream-id "x")
                                 (stream-write stream-id "y")
                                 (stream-finish stream-id))
                               :name "http-lisp-smoke-response-stream")
                              (make-response :body (stream-body stream-id))))
                          :name :download))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (setf client (make-client))
           (sleep 0.2)
           (let ((response (await-response client :get (request-url port "/hello"))))
             (smoke-check "http1-status" (= (gethash :status response) 200))
             (smoke-check "http1-body" (string= (response-body-string response) "hello")))
           (let ((response (await-response client :post (request-url port "/upload") :body "hi!")))
             (smoke-check "request-stream" (string= (response-body-string response) "upload:hi!")))
           (let ((response (await-response client :get (request-url port "/download") :response-body-mode :stream)))
             (smoke-check "response-stream" (string= (response-body-string response) "xy"))))
      (when client
        (free-client client))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-json-smoke ()
  (let* ((port 39084)
         (server nil)
         (client nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                 (start-server
                  :bind (format nil "127.0.0.1:~A" port)
                  :auto-dispatch nil
                  :routes
                  (list
                   (route :get "/json"
                          (lambda (request)
                            (declare (ignore request))
                            (make-json-response
                             (json-object "ok" t
                                          "count" 3
                                          "items" (json-array "one" :null nil))))
                          :name :json-response)
                   (route :post "/echo-json"
                          (lambda (request)
                            (let ((payload (request-json request)))
                              (make-json-response
                               (json-object "name" (gethash "name" payload)
                                            "items" (gethash "items" payload)
                                            "missing" (gethash "missing" payload)
                                            "flag" (gethash "flag" payload)))))
                          :name :json-echo))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (setf client (make-client))
           (sleep 0.2)
           (let* ((response (await-response client :get (request-url port "/json")))
                  (json (response-json response))
                  (items (gethash "items" json)))
             (smoke-check "json-response-status" (= (gethash :status response) 200))
             (smoke-check "json-response-content-type"
                          (search "application/json" (response-header response "content-type" "")))
             (smoke-check "json-response-body"
                          (and (eq (gethash "ok" json) t)
                               (= (gethash "count" json) 3)
                               (string= (aref items 0) "one")
                               (eq (aref items 1) :null)
                               (null (aref items 2)))))
           (let* ((payload (json-object "name" "ada"
                                        "items" (json-array 1 2 3)
                                        "missing" :null
                                        "flag" nil))
                  (response (await-response client :post (request-url port "/echo-json") :json payload))
                  (json (response-json response))
                  (items (gethash "items" json)))
             (smoke-check "json-request-response"
                          (and (string= (gethash "name" json) "ada")
                               (= (aref items 0) 1)
                               (= (aref items 2) 3)
                               (eq (gethash "missing" json) :null)
                               (null (gethash "flag" json)))))
           (let ((output (uiop:run-program
                          (list "curl" "-sS" "-o" "-" "-w" "\n%{http_code}"
                                "-H" "content-type: application/json"
                                "--data" "{bad"
                                (request-url port "/echo-json"))
                          :output :string
                          :error-output :string)))
             (smoke-check "json-malformed"
                          (and (search "invalid json body" output)
                               (search "400" output))
                          output))
           (let ((bad-object (make-hash-table)))
             (setf (gethash :not-a-string bad-object) "bad")
             (smoke-check "json-object-key-validation"
                          (handler-case
                              (progn
                                (client-request-start client :post (request-url port "/echo-json") :json bad-object)
                                nil)
                            (http-library-error () t)))))
      (when client
        (free-client client))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-structured-format-smoke ()
  (let* ((port 39085)
         (server nil)
         (client nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                 (start-server
                  :bind (format nil "127.0.0.1:~A" port)
                  :auto-dispatch nil
                  :routes
                  (list
                   (route :post "/cbor"
                          (lambda (request)
                            (let ((payload (request-cbor request)))
                              (make-cbor-response
                               (json-object "format" "cbor"
                                            "name" (gethash "name" payload)
                                            "items" (gethash "items" payload)))))
                          :name :cbor)
                   (route :post "/messagepack"
                          (lambda (request)
                            (let ((payload (request-messagepack request)))
                              (make-messagepack-response
                               (json-object "format" "messagepack"
                                            "name" (gethash "name" payload)
                                            "items" (gethash "items" payload)))))
                          :name :messagepack)
                   (route :post "/jsonl"
                          (lambda (request)
                            (make-jsonl-response (request-jsonl request)))
                          :name :jsonl)
                   (route :post "/ndjson"
                          (lambda (request)
                            (make-ndjson-response (request-ndjson request)))
                          :name :ndjson))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (setf client (make-client))
           (sleep 0.2)
           (let* ((payload (json-object "name" "ada" "items" (json-array 1 2 3)))
                  (response (await-response client :post (request-url port "/cbor") :cbor payload))
                  (cbor (response-cbor response)))
             (smoke-check "cbor-roundtrip"
                          (and (string= (gethash "format" cbor) "cbor")
                               (string= (gethash "name" cbor) "ada")
                               (= (aref (gethash "items" cbor) 2) 3))))
           (let* ((payload (json-object "name" "grace" "items" (json-array "a" "b")))
                  (response (await-response client :post (request-url port "/messagepack") :messagepack payload))
                  (messagepack (response-messagepack response)))
             (smoke-check "messagepack-roundtrip"
                          (and (string= (gethash "format" messagepack) "messagepack")
                               (string= (gethash "name" messagepack) "grace")
                               (string= (aref (gethash "items" messagepack) 1) "b"))))
           (let* ((records (json-array (json-object "n" 1) (json-object "n" 2)))
                  (response (await-response client :post (request-url port "/jsonl") :jsonl records))
                  (jsonl (response-jsonl response)))
             (smoke-check "jsonl-roundtrip"
                          (and (= (length jsonl) 2)
                               (= (gethash "n" (aref jsonl 0)) 1)
                               (= (gethash "n" (aref jsonl 1)) 2))))
           (let* ((records (json-array (json-object "n" 3) (json-object "n" 4)))
                  (response (await-response client :post (request-url port "/ndjson") :ndjson records))
                  (ndjson (response-ndjson response)))
             (smoke-check "ndjson-roundtrip"
                          (and (= (length ndjson) 2)
                               (= (gethash "n" (aref ndjson 0)) 3)
                               (= (gethash "n" (aref ndjson 1)) 4))))
           (let ((output (uiop:run-program
                          (list "curl" "-sS" "-o" "-" "-w" "\n%{http_code}"
                                "-H" "content-type: application/x-ndjson"
                                "--data" "{bad"
                                (request-url port "/ndjson"))
                          :output :string
                          :error-output :string)))
             (smoke-check "ndjson-malformed"
                          (and (search "invalid ndjson body" output)
                               (search "400" output))
                          output)))
      (when client
        (free-client client))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-https-smoke (cert-path key-path)
  (let* ((port 39443)
         (server nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                  (start-server
                   :bind (format nil "127.0.0.1:~A" port)
                   :auto-dispatch nil
                   :tls-cert-path cert-path
                  :tls-key-path key-path
                  :routes
                  (list
                   (route :get "/tls"
                          (lambda (request)
                            (declare (ignore request))
                            (make-response :body "tls-ok"))
                          :name :tls))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (sleep 0.2)
           (let ((body (uiop:run-program
                        (list "curl" "-ksS" "--max-time" "5"
                              (format nil "https://127.0.0.1:~A/tls" port))
                        :output :string
                        :error-output :string)))
             (smoke-check "https" (string= body "tls-ok") body)))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-http3-smoke (cert-path key-path)
  (let* ((port 39444)
         (server nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                  (start-server
                   :bind (format nil "127.0.0.1:~A" port)
                   :auto-dispatch nil
                   :tls-cert-path cert-path
                  :tls-key-path key-path
                  :enable-http3 t
                  :routes
                  (list
                   (route :get "/h3"
                          (lambda (request)
                            (declare (ignore request))
                            (make-response :body "h3-ok"))
                          :name :h3))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (sleep 0.3)
           (let* ((manifest (namestring (project-path "tests/support/h3-smoke-client/Cargo.toml")))
                  (url (format nil "https://127.0.0.1:~A/h3" port))
                  (output (uiop:run-program
                           (list "cargo" "run" "--quiet" "--manifest-path" manifest "--" url)
                           :output :string
                           :error-output :string)))
             (smoke-check "http3"
                          (search "status=200 path=/h3 body=h3-ok" output)
                          output)))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-websocket-smoke ()
  (let* ((port 39081)
         (server nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                  (start-server
                   :bind (format nil "127.0.0.1:~A" port)
                   :auto-dispatch nil
                   :routes
                  (list
                   (route :get "/ws"
                          (lambda (request)
                            (let ((websocket (request-websocket request)))
                              (bt:make-thread
                               (lambda ()
                                 (let ((message (websocket-wait websocket :timeout-ms 5000)))
                                   (when (and message (eq (getf message :kind) :text))
                                     (websocket-send-text websocket (format nil "echo:~A" (getf message :data)))
                                     (websocket-close websocket))))
                               :name "http-lisp-smoke-websocket")
                              (accept-websocket request)))
                          :name :websocket))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (sleep 0.2)
           (let* ((manifest (namestring (project-path "tests/support/ws-smoke-client/Cargo.toml")))
                  (url (format nil "ws://127.0.0.1:~A/ws" port))
                  (output (uiop:run-program
                           (list "cargo" "run" "--quiet" "--manifest-path" manifest "--" url)
                           :output :string
                           :error-output :string)))
             (smoke-check "websocket"
                          (search "text=echo:hi" output)
                          output)))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
         (free-server server)))))

(defun sse-patch-event (html)
  (format nil "event: datastar-patch-elements~%data: elements ~A~%~%" html))

(defun run-sse-smoke ()
  (let* ((port 39082)
         (server nil)
         (dispatcher nil)
         (stop-dispatcher nil)
         (dispatcher-error nil))
    (unwind-protect
         (progn
           (setf server
                 (start-server
                  :bind (format nil "127.0.0.1:~A" port)
                  :auto-dispatch nil
                  :routes
                  (list
                   (route :get "/events"
                          (lambda (request)
                            (declare (ignore request))
                            (let ((stream-id (make-http-stream)))
                              (bt:make-thread
                               (lambda ()
                                 (dotimes (index 3)
                                   (stream-write stream-id
                                                 (sse-patch-event
                                                  (format nil "<div id=\"tick\">tick-~A</div>" index)))
                                   (sleep 0.05))
                                 (stream-finish stream-id))
                               :name "http-lisp-smoke-sse")
                              (make-response
                               :headers (make-headers "content-type" "text/event-stream"
                                                      "cache-control" "no-cache")
                               :body (stream-body stream-id))))
                          :name :events))))
           (multiple-value-setq (dispatcher stop-dispatcher dispatcher-error)
             (make-dispatcher server))
           (sleep 0.2)
           (let ((output (uiop:run-program
                          (list "curl" "-sS" "-N" "-D" "-" "--max-time" "5"
                                (request-url port "/events"))
                          :output :string
                          :error-output :string)))
             (smoke-check "sse-content-type"
                          (search "content-type: text/event-stream" (string-downcase output))
                          output)
             (smoke-check "sse-event-frames"
                          (and (search "event: datastar-patch-elements" output)
                               (search "data: elements <div id=\"tick\">tick-0</div>" output)
                               (search "data: elements <div id=\"tick\">tick-2</div>" output))
                          output)))
      (when dispatcher
        (join-dispatcher dispatcher stop-dispatcher dispatcher-error))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-managed-execution-smoke ()
  (let* ((port 39083)
         (server nil)
         (parallel-client nil)
         (deferred-client nil)
         (fast-client nil))
    (unwind-protect
         (progn
           (setf server
                 (start-server
                  :bind (format nil "127.0.0.1:~A" port)
                  :dispatch-workers 1
                  :application-workers 2
                  :blocking-workers 2
                  :routes
                  (list
                   (route :get "/parallel"
                          (lambda (request)
                            (declare (ignore request))
                            (let ((future (lparallel:future
                                            (sleep 0.1)
                                            "future"))
                                  (task (run-application-task
                                         (lambda ()
                                           (sleep 0.1)
                                           "task"))))
                              (make-response
                               :body (format nil "~A/~A"
                                             (lparallel:force future)
                                             (await-task task)))))
                          :name :parallel)
                   (route :get "/deferred"
                          (lambda (request)
                            (respond-later
                             request
                             (lambda ()
                               (sleep 1.0)
                               (make-response :body "deferred"))))
                          :name :deferred)
                   (route :get "/fast"
                          (lambda (request)
                            (declare (ignore request))
                            (make-response :body "fast"))
                          :name :fast))))
           (sleep 0.2)
           (setf parallel-client (make-client))
           (let ((response (await-response parallel-client :get (request-url port "/parallel"))))
             (smoke-check "managed-application-kernel"
                          (string= (response-body-string response) "future/task")))
           (setf deferred-client (make-client)
                 fast-client (make-client))
           (client-request-start deferred-client :get (request-url port "/deferred") :timeout-ms 5000)
           (sleep 0.1)
           (client-request-start fast-client :get (request-url port "/fast") :timeout-ms 1000)
           (let ((fast-response (wait-completion fast-client :timeout-ms 500)))
             (smoke-check "managed-deferred-dispatch-free"
                          (and fast-response
                               (string= (response-body-string fast-response) "fast"))))
           (let ((deferred-response (wait-completion deferred-client :timeout-ms 3000)))
             (smoke-check "managed-deferred-response"
                          (and deferred-response
                               (string= (response-body-string deferred-response) "deferred")))))
      (when parallel-client
        (free-client parallel-client))
      (when deferred-client
        (free-client deferred-client))
      (when fast-client
        (free-client fast-client))
      (when server
        (stop-server server)
        (free-server server)))))

(defun run-central-shutdown-smoke ()
  (let* ((script (namestring (project-path "examples/basic-server.lisp")))
         (command (format nil "sbcl --script '~A' & pid=$!; sleep 2; kill -INT \"$pid\"; wait \"$pid\"; rc=$?; test \"$rc\" -eq 130" script))
         (output (uiop:run-program
                  (list "/bin/sh" "-c" command)
                  :output :string
                  :error-output :output)))
    (smoke-check "central-shutdown"
                 (and (search "Interrupt received; gracefully shutting down HTTP servers" output)
                      (not (search "Unhandled" output))
                      (not (search "CORRUPTION" output)))
                 output)))

(defun run-smoke ()
  (check-http-abi)
  (multiple-value-bind (cert-path key-path) (ensure-test-tls-files)
    (run-tracing-smoke)
    (run-http1-smoke)
    (run-json-smoke)
    (run-structured-format-smoke)
    (run-https-smoke cert-path key-path)
    (run-http3-smoke cert-path key-path)
    (run-sse-smoke)
    (run-managed-execution-smoke)
    (run-websocket-smoke)
    (run-central-shutdown-smoke))
  (format t "~&live-smoke=ok~%"))
