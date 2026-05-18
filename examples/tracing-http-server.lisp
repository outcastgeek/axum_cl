(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(defun tracing-http-port ()
  (let ((value (uiop:getenv "HTTP_LISP_TRACE_PORT")))
    (or (and value (ignore-errors (parse-integer value :junk-allowed nil)))
        3018)))

(defparameter *tracing-http-port* (tracing-http-port))
(defvar *trace-output-lock* (bt:make-lock "http-lisp-example-trace-output"))
(defvar *rust-trace-output-thread* nil)
(defvar *rust-trace-output-stop-p* nil)

(defun rust-trace-output-printer-loop ()
  (loop until *rust-trace-output-stop-p*
        for output = (wait-trace-output :timeout-ms 100)
        do (when output
             (bt:with-lock-held (*trace-output-lock*)
               (write-string output)
               (finish-output)))))

(defun start-rust-trace-output-printer ()
  (setf *rust-trace-output-stop-p* nil
        *rust-trace-output-thread*
        (bt:make-thread #'rust-trace-output-printer-loop
                        :name "http-lisp-example-rust-trace-output")))

(defun stop-rust-trace-output-printer ()
  (setf *rust-trace-output-stop-p* t)
  (when *rust-trace-output-thread*
    (bt:join-thread *rust-trace-output-thread*))
  (setf *rust-trace-output-thread* nil)
  nil)

(defun stop-tracing-http-example ()
  (stop-rust-trace-output-printer)
  (stop-tracing))

(defun handler-start-fields (request)
  (trace-fields "handler" "work"
                "trace-span-id" (gethash :trace-span-id request)))

(defun traced-work-response (request)
  (with-current-trace-span (gethash :trace-span-id request)
    (trace-event :info "example.http.handler-start"
                 :target "http_lisp.examples"
                 :fields (handler-start-fields request))
    (with-trace-span ("example.http.lisp-work"
                      :level :info
                      :target "http_lisp.examples"
                      :fields (trace-fields "operation" "build-response"))
      (with-trace-span ("example.http.validate"
                        :level :debug
                        :target "http_lisp.examples"
                        :fields (trace-fields "source" "request-map"))
        (trace-event :debug "example.http.validated"
                     :target "http_lisp.examples"
                     :fields (trace-fields "valid" t)))
      (with-trace-span ("example.http.load-data"
                        :level :info
                        :target "http_lisp.examples"
                        :fields (trace-fields "dataset" "example"))
        (sleep 0.01)
        (trace-current-span-record (trace-fields "rows" 3))
        (with-trace-span ("example.http.cache-check"
                          :level :debug
                          :target "http_lisp.examples"
                          :fields (trace-fields "cache" "local"))
          (trace-event :debug "example.http.cache-miss"
                       :target "http_lisp.examples"
                       :fields (trace-fields "key" "work-response"))))
      (with-trace-span ("example.http.render"
                        :level :info
                        :target "http_lisp.examples"
                        :fields (trace-fields "format" "json"))
        (trace-current-span-record (trace-fields "phase" "rendering"))
        (with-trace-span ("example.http.serialize"
                          :level :debug
                          :target "http_lisp.examples"
                          :fields (trace-fields "codec" "json"))
          (trace-event :info "example.http.handler-finish"
                       :target "http_lisp.examples"
                       :fields (trace-fields "status" 200)))))
    (make-json-response
     (json-object "ok" t
                  "request_id" (gethash :request-id request)
                  "parent_trace_span_id" (gethash :trace-span-id request)))))

(defun tracing-state-response ()
  (let ((state (tracing-state)))
    (make-json-response
     (json-object "installed" (getf state :installed-p)
                  "running" (getf state :running-p)
                   "queued_records" (getf state :queued-records)
                   "capacity" (getf state :capacity)
                   "overflow_policy" (string-downcase (symbol-name (getf state :overflow-policy)))
                   "fmt" (string-downcase (symbol-name (getf state :fmt)))
                   "fmt_output" (string-downcase (symbol-name (getf state :fmt-output)))
                   "total_records" (getf state :total-records)
                  "dropped_records" (getf state :dropped-records)))))

(defun filter-response (filter)
  (set-tracing-filter filter)
  (make-json-response (json-object "filter" filter)))

(when (example-bridge-ready-p)
  (start-tracing :filter (if (example-env-enabled-p "HTTP_LISP_TRACE") "" "trace")
                 :env-var "HTTP_LISP_TRACE"
                 :regex nil
                 :capacity 4096
                 :overflow-policy :drop-newest
                 :capture :none
                 :include-current-spans t
                 :fmt :compact
                 :fmt-output :queue)
  (drain-trace-output))

(if (example-bridge-ready-p)
    (let ((server (start-server
                   :bind (format nil "127.0.0.1:~A" *tracing-http-port*)
                   :routes (list
                            (route :get "/work"
                                   #'traced-work-response
                                   :name :work)
                            (route :get "/state"
                                   (lambda (request)
                                     (declare (ignore request))
                                     (tracing-state-response))
                                   :name :state)
                            (route :post "/filter/trace"
                                   (lambda (request)
                                     (declare (ignore request))
                                     (filter-response "trace"))
                                   :name :filter-trace)
                            (route :post "/filter/warn"
                                   (lambda (request)
                                     (declare (ignore request))
                                     (filter-response "warn"))
                                   :name :filter-warn)))))
      (format t "~&Tracing HTTP server is writing Rust :compact tracing output from Lisp-provided data.~%")
      (format t "~&Set HTTP_LISP_TRACE to override the initial Rust tracing filter.~%")
      (format t "~&Try: curl http://127.0.0.1:~A/work~%" *tracing-http-port*)
      (format t "~&Try: curl http://127.0.0.1:~A/state~%" *tracing-http-port*)
      (format t "~&Try: curl -X POST http://127.0.0.1:~A/filter/warn~%" *tracing-http-port*)
      (format t "~&Try: curl -X POST http://127.0.0.1:~A/filter/trace~%" *tracing-http-port*)
      (start-rust-trace-output-printer)
      (run-until-interrupted server nil nil nil #'stop-tracing-http-example))
    (example-bridge-not-ready))
