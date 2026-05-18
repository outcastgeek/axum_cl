(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

(in-package #:http-lisp-examples)

(defun tracing-example-filter ()
  (if (example-env-enabled-p "HTTP_LISP_TRACE") "" "trace"))

(defun tracing-example-fmt ()
  (let ((value (uiop:getenv "HTTP_LISP_TRACE_FMT")))
    (cond
      ((null value) :compact)
      ((string-equal value "full") :full)
      ((string-equal value "compact") :compact)
      ((string-equal value "pretty") :pretty)
      ((string-equal value "json") :json)
      ((string-equal value "off") :off)
      (t :compact))))

(defun configure-rust-tracing (fmt)
  (let ((state (start-tracing :filter (tracing-example-filter)
                              :env-var "HTTP_LISP_TRACE"
                              :regex nil
                              :capacity 128
                              :overflow-policy :drop-oldest
                              :capture :none
                              :include-current-spans t
                              :fmt fmt
                              :fmt-output :queue)))
    (drain-trace-output)
    state))

(defun emit-structured-event ()
  (trace-event :info "example.structured-event"
               :target "http_lisp.examples"
               :fields (trace-fields
                        "null" :null
                        "boolean" t
                        "signed" -42
                        "unsigned" (ash 1 70)
                        "float" 3.5d0
                        "string" "hello"
                        "bytes" (make-array 4 :element-type '(unsigned-byte 8)
                                             :initial-contents '(222 173 190 239))
                        "array" (json-array "alpha" 7 nil)
                        "object" (trace-fields "nested" t "answer" 42))))

(defun emit-manual-spans ()
  (let ((root (make-trace-span "example.root"
                               :level :info
                               :target "http_lisp.examples"
                               :fields (trace-fields "component" "tracing-basics"))))
    (unwind-protect
         (let ((entry (trace-span-enter root)))
           (unwind-protect
                (progn
                  (trace-span-record root (trace-fields "phase" "entered"))
                  (trace-event :info "example.inside-root"
                               :target "http_lisp.examples"
                               :fields (trace-fields "span-id" (trace-span-id root)))
                  (let ((follow-up (make-trace-span "example.follow-up"
                                                    :level :debug
                                                    :target "http_lisp.examples"
                                                    :follows-from root
                                                    :fields (trace-fields "reason" "follows-from-demo"))))
                    (trace-span-close follow-up)))
             (trace-span-exit entry)))
      (trace-span-close root))))

(defun emit-nested-spans ()
  (with-trace-span ("example.pipeline"
                    :level :info
                    :target "http_lisp.examples"
                    :fields (trace-fields "cleanup" "unwind-protect"))
    (trace-event :info "example.pipeline.start"
                 :target "http_lisp.examples"
                 :fields (trace-fields "current-span-id" (current-trace-span-id)))
    (with-trace-span ("example.pipeline.validate"
                      :level :debug
                      :target "http_lisp.examples"
                      :fields (trace-fields "stage" "validation"))
      (trace-current-span-record (trace-fields "phase" "validate"))
      (with-trace-span ("example.pipeline.validate.schema"
                        :level :debug
                        :target "http_lisp.examples"
                        :fields (trace-fields "schema" "example-v1"))
        (trace-event :debug "example.pipeline.schema-ok"
                     :target "http_lisp.examples"
                     :fields (trace-fields "required-fields" (json-array "id" "payload"))))
      (with-trace-span ("example.pipeline.validate.rules"
                        :level :debug
                        :target "http_lisp.examples"
                        :fields (trace-fields "rule-count" 3))
        (trace-event :debug "example.pipeline.rules-ok"
                     :target "http_lisp.examples"
                     :fields (trace-fields "valid" t)))
      (trace-event :debug "example.pipeline.validated"
                   :target "http_lisp.examples"
                   :fields (trace-fields "valid" t)))
    (with-trace-span ("example.pipeline.persist"
                      :level :info
                      :target "http_lisp.examples"
                      :fields (trace-fields "stage" "persistence"))
      (trace-current-span-record (trace-fields "phase" "persist"))
      (with-trace-span ("example.pipeline.persist.write"
                        :level :info
                        :target "http_lisp.examples"
                        :fields (trace-fields "store" "primary"))
        (trace-event :info "example.pipeline.persisted"
                     :target "http_lisp.examples"
                     :fields (trace-fields "rows" 1)))
      (with-trace-span ("example.pipeline.persist.audit"
                        :level :debug
                        :target "http_lisp.examples"
                        :fields (trace-fields "sink" "audit-log"))
        (trace-event :debug "example.pipeline.audit-recorded"
                     :target "http_lisp.examples"
                     :fields (trace-fields "bytes" 128))))))

(defun emit-and-print-rust-output (thunk)
  (funcall thunk)
  (print-captured-rust-trace-output))

(defun run-tracing-basics ()
  (unwind-protect
       (progn
         (format t "~&Installing Rust tracing_subscriber from Common Lisp configuration.~%")
         (format t "~&Common Lisp only passes trace data; Rust tracing handles filtering, spans, and formatting.~%")
         (format t "~&Set HTTP_LISP_TRACE to override the initial Rust tracing filter.~%")
         (format t "~&Set HTTP_LISP_TRACE_FMT to compact, full, pretty, json, or off. Default is compact.~%")
         (let ((state (configure-rust-tracing (tracing-example-fmt))))
           (format t "~&Tracing configured: fmt=~(~A~) fmt-output=~(~A~) capture=none capacity=~A overflow=~(~A~)~%"
                   (getf state :fmt)
                   (getf state :fmt-output)
                   (getf state :capacity)
                   (getf state :overflow-policy)))

         (emit-and-print-rust-output #'emit-structured-event)
         (emit-and-print-rust-output #'emit-manual-spans)
         (emit-and-print-rust-output #'emit-nested-spans)

         (format t "~&Turning Rust tracing output off.~%")
         (configure-rust-tracing :off))
    (stop-tracing)))

(if (example-bridge-ready-p)
    (run-tracing-basics)
    (example-bridge-not-ready))
