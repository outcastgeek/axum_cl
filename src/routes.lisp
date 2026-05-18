;;;; routes.lisp

(in-package #:http-lisp)

(defvar *route-id-lock* (bt:make-lock "http route id lock"))
(defvar *next-route-id* 0)
(defvar *next-handler-id* 0)
(defvar *active-server-lock* (bt:make-lock "http active server lock"))
(defvar *active-servers* nil)
(defvar *shutdown-hooks-installed-p* nil)
#+sbcl
(defvar *previous-debugger-hook* nil)

(defun %next-route-id ()
  (bt:with-lock-held (*route-id-lock*)
    (incf *next-route-id*)))

(defun %next-handler-id ()
  (bt:with-lock-held (*route-id-lock*)
    (incf *next-handler-id*)))

(defun %check-http-code (code operation)
  (unless (= code +http-success+)
    (error 'http-library-error
           :message (format nil "~A failed with Rust error code ~A." operation code)))
  code)

(defun %register-active-server (server)
  (bt:with-lock-held (*active-server-lock*)
    (pushnew server *active-servers* :test #'eq))
  server)

(defun %unregister-active-server (server)
  (bt:with-lock-held (*active-server-lock*)
    (setf *active-servers* (remove server *active-servers* :test #'eq)))
  server)

(defun %active-server-snapshot ()
  (bt:with-lock-held (*active-server-lock*)
    (copy-list *active-servers*)))

(defun shutdown-active-servers (&key (timeout-ms 30000))
  (dolist (server (%active-server-snapshot))
    (handler-case
        (stop-server server :timeout-ms timeout-ms)
      (condition (condition)
        (format *error-output* "~&Failed to gracefully shut down HTTP server: ~A~%" condition))))
  nil)

#+sbcl
(defun %interactive-interrupt-p (condition)
  (typep condition 'sb-sys:interactive-interrupt))

#-sbcl
(defun %interactive-interrupt-p (condition)
  (declare (ignore condition))
  nil)

#+sbcl
(defun %invoke-debugger-hook (condition hook)
  (declare (ignore hook))
  (if (%interactive-interrupt-p condition)
      (progn
        (format *error-output* "~&Interrupt received; gracefully shutting down HTTP servers...~%")
        (finish-output *error-output*)
        (shutdown-active-servers)
        (sb-ext:quit :unix-status 130))
      (when *previous-debugger-hook*
        (funcall *previous-debugger-hook* condition *previous-debugger-hook*))))

(defun %ensure-shutdown-hooks ()
  (bt:with-lock-held (*active-server-lock*)
    (unless *shutdown-hooks-installed-p*
      #+sbcl
      (progn
        (setf *previous-debugger-hook* sb-ext:*invoke-debugger-hook*)
        (setf sb-ext:*invoke-debugger-hook* #'%invoke-debugger-hook)
        (pushnew #'shutdown-active-servers sb-ext:*exit-hooks* :test #'eq))
      (setf *shutdown-hooks-installed-p* t))))

(defun make-server ()
  (make-instance 'server :pointer (ffi-server-new)))

(defun free-server (server &key (timeout-ms 30000))
  (unless (server-freed-p server)
    (stop-server server :timeout-ms timeout-ms)
    (%unregister-active-server server)
    (shutdown-server-execution server)
    (ffi-server-free (server-pointer server))
    (setf (server-freed-p server) t
          (server-dispatch-error server) nil
          (server-route-table-version server) 0
          (server-handlers server) (make-hash-table)
          (server-named-routes server) (make-hash-table :test 'equal)))
  nil)

(defun start-server (&key (bind "127.0.0.1:3000") routes tls-cert-path tls-key-path (request-timeout-ms 30000) (max-body-bytes 1048576) stream-request-bodies enable-http3 (auto-dispatch t) (dispatch-workers *default-dispatch-workers*) (application-workers *default-application-workers*) (blocking-workers *default-blocking-workers*))
  (let ((server (make-server))
        (started nil))
    (unwind-protect
         (progn
           (%ensure-shutdown-hooks)
           (ensure-server-execution server
                                    :application-workers application-workers
                                    :blocking-workers blocking-workers)
           (when routes
             (set-routes server routes))
           (ffi-server-start (server-pointer server)
                             :bind bind
                             :tls-cert-path tls-cert-path
                             :tls-key-path tls-key-path
                             :request-timeout-ms request-timeout-ms
                             :max-body-bytes max-body-bytes
                             :stream-request-bodies stream-request-bodies
                             :enable-http3 enable-http3)
           (%register-active-server server)
           (when auto-dispatch
             (start-server-dispatch server :workers dispatch-workers))
           (setf started t)
           server)
      (unless started
        (free-server server)))))

(defun stop-server (server &key (mode 0) (timeout-ms 30000))
  (unless (server-freed-p server)
    (setf (server-dispatch-stop-p server) t)
    (let ((code (ffi-server-shutdown (server-pointer server) mode timeout-ms)))
      (unless (= code +http-error-not-running+)
        (%check-http-code code "http_server_shutdown")))
    (stop-server-dispatch server))
  server)

(defun server-state (server)
  (ffi-server-state (server-pointer server)))

(defun server-running-p (server)
  (getf (server-state server) :running))

(defun %canonical-route-name (name)
  (etypecase name
    (keyword name)
    (symbol (intern (symbol-name name) :keyword))
    (string name)))

(defun %method-string (method)
  (etypecase method
    (keyword (string-upcase (symbol-name method)))
    (symbol (string-upcase (symbol-name method)))
    (string (string-upcase method))))

(defun %method-list (method)
  (mapcar #'%method-string (if (listp method) method (list method))))

(defun route (method path handler &key name host (priority 0))
  (let ((route-name (%canonical-route-name (or name
                                               (and (symbolp handler) handler)
                                               (error 'http-library-error
                                                      :message "Anonymous routes require an explicit route name.")))))
    (%make-route-definition
     :route-id (%next-route-id)
     :handler-id (%next-handler-id)
     :name route-name
     :methods (%method-list method)
     :path-pattern path
     :host-pattern (or host "")
     :priority priority
     :handler handler)))

(defmacro defroute (function-name (method path &key name host (priority 0)) &body body)
  `(progn
     (defun ,function-name (request)
       ,@body)
     (route ,method ,path ',function-name
            :name ,(or name (intern (symbol-name function-name) :keyword))
            :host ,host
            :priority ,priority)))

(defun %validate-routes (routes)
  (let ((seen (make-hash-table :test 'equal)))
    (dolist (route routes)
      (let ((name (route-definition-name route)))
        (when (gethash name seen)
          (error 'http-library-error
                 :message (format nil "Duplicate route name: ~S" name)))
        (setf (gethash name seen) route))))
  routes)

(defun %apply-middleware (handler middleware)
  (dolist (wrapper (reverse middleware) handler)
    (setf handler (funcall wrapper handler))))

(defun %refresh-server-handlers (server)
  (let ((handlers (make-hash-table)))
    (dolist (route (server-routes server))
      (setf (gethash (route-definition-handler-id route) handlers)
            (%apply-middleware (route-definition-handler route)
                               (server-middleware server))))
    (setf (server-handlers server) handlers)))

(defun use-middleware (server middleware)
  (setf (server-middleware server)
        (append (server-middleware server) (list middleware)))
  (%refresh-server-handlers server)
  server)

(defun set-error-handler (server handler)
  (setf (server-error-handler server) handler)
  server)

(defun set-routes (server routes)
  (let* ((routes (%validate-routes routes))
         (version (1+ (server-route-table-version server)))
         (named-routes (make-hash-table :test 'equal)))
    (ffi-routes-swap (server-pointer server) routes version)
    (dolist (route routes)
      (setf (gethash (route-definition-name route) named-routes) route))
    (setf (server-route-table-version server) version
          (server-routes server) routes
          (server-named-routes server) named-routes)
    (%refresh-server-handlers server)
    version))

(defun %split-param-name-end (string start)
  (loop for index from start below (length string)
        for char = (char string index)
        when (member char '(#\/ #\. #\? #\#) :test #'char=)
          return index
        finally (return (length string))))

(defun %param-value (params name)
  (cond
    ((hash-table-p params) (gethash name params))
    ((listp params) (cdr (assoc name params :test #'equal)))
    (t nil)))

(defun %unreserved-char-p (char)
  (or (alphanumericp char)
      (member char '(#\- #\_ #\. #\~) :test #'char=)))

(defun %percent-encode (value)
  (let ((string (princ-to-string value)))
    (with-output-to-string (out)
      (loop for char across string
            for code = (char-code char)
            do (if (%unreserved-char-p char)
                   (write-char char out)
                   (format out "%~2,'0X" code))))))

(defun %fill-path-template (template path-params)
  (with-output-to-string (out)
    (loop with length = (length template)
          for index = 0 then next-index
          while (< index length)
          for char = (char template index)
          for next-index = (1+ index)
          do (cond
               ((or (char= char #\:) (char= char #\*))
                (let* ((name-start (1+ index))
                       (name-end (%split-param-name-end template name-start))
                       (name (subseq template name-start name-end))
                       (value (%param-value path-params name)))
                  (unless value
                    (error 'http-library-error
                           :message (format nil "Missing URL path parameter ~S." name)))
                  (write-string (%percent-encode value) out)
                  (setf next-index name-end)))
               (t (write-char char out))))))

(defun %append-query-string (path query)
  (if (null query)
      path
      (with-output-to-string (out)
        (write-string path out)
        (write-char #\? out)
        (loop for (key . value) in query
              for first = t then nil
              do (let ((values (if (and (listp value) (not (stringp value))) value (list value))))
                   (dolist (single-value values)
                     (unless first
                       (write-char #\& out))
                     (setf first nil)
                     (write-string (%percent-encode key) out)
                     (write-char #\= out)
                     (write-string (%percent-encode single-value) out)))))))

(defun %absolute-url (context path scheme host port)
  (let* ((scheme (or scheme
                     (and (hash-table-p context) (gethash :scheme context))
                     :http))
         (host (or host
                   (and (hash-table-p context) (gethash :server-name context))
                   (error 'http-library-error :message "Absolute URL generation requires a host.")))
         (port (or port (and (hash-table-p context) (gethash :server-port context))))
         (scheme-string (string-downcase (string scheme))))
    (format nil "~A://~A~@[~A~]~A"
            scheme-string
            host
            (and port
                 (not (or (and (string= scheme-string "http") (= port 80))
                          (and (string= scheme-string "https") (= port 443))))
                 (format nil ":~A" port))
            path)))

(defun url-for (context route-name &key path-params query absolute scheme host port)
  (let* ((server (if (typep context 'server)
                     context
                     (and (hash-table-p context) (gethash :server context))))
         (route (and server
                     (gethash (%canonical-route-name route-name)
                              (server-named-routes server)))))
    (unless route
      (error 'http-library-error
             :message (format nil "Unknown route name: ~S" route-name)))
    (let* ((path (%fill-path-template (route-definition-path-pattern route) path-params))
           (url (%append-query-string path query)))
      (if absolute
          (%absolute-url context url scheme host port)
          url))))

(defun %route-name-for-id (server route-id)
  (loop for route being the hash-values of (server-named-routes server)
        when (= (route-definition-route-id route) route-id)
          return (route-definition-name route)))

(defun %request-scheme (scheme-code)
  (case scheme-code
    (0 :http)
    (1 :https)
    (2 :ws)
    (3 :wss)
    (t :http)))

(defun request-event->request-map (server event)
  (let* ((request (make-hash-table :test 'eq))
         (request-id (getf event :request-id))
         (route-id (getf event :route-id))
         (body-kind (getf event :body-kind)))
    (setf (gethash :server request) server
          (gethash :request-id request) request-id
          (gethash :request-method request) (intern (string-upcase (getf event :method)) :keyword)
          (gethash :uri request) (getf event :uri)
          (gethash :query-string request) (getf event :query-string)
          (gethash :protocol request) (getf event :protocol)
          (gethash :remote-addr request) (getf event :remote-addr)
          (gethash :server-name request) (getf event :server-name)
          (gethash :server-port request) (getf event :server-port)
          (gethash :scheme request) (%request-scheme (getf event :scheme-code))
          (gethash :route-table-version request) (getf event :route-table-version)
          (gethash :route-id request) route-id
          (gethash :route-name request) (%route-name-for-id server route-id)
          (gethash :trace-span-id request) (getf event :trace-span-id)
          (gethash :path-params request) (getf event :path-params)
          (gethash :headers request) (getf event :headers)
          (gethash :%handler-id request) (getf event :handler-id))
    (cond
      ((%structured-body-kind-p body-kind)
       (let ((body (getf event :structured-body))
             (key (getf event :structured-body-key)))
         (setf (gethash :body request) body
               (gethash key request) body)))
      ((= body-kind +http-body-buffer+)
       (setf (gethash :body request) (getf event :body)))
      ((= body-kind +http-body-stream+)
       (setf (gethash :body request) (stream-body (getf event :body-stream-id))))
      ((= body-kind +http-body-websocket+)
       (let ((websocket (make-websocket (getf event :body-stream-id))))
         (setf (gethash :body request) websocket
               (gethash :websocket request) websocket))))
    request))

(defun poll-request (server)
  (let ((event (ffi-server-poll-request (server-pointer server))))
    (and event (request-event->request-map server event))))

(defun wait-request (server &key (timeout-ms 1000))
  (let ((event (ffi-server-wait-request (server-pointer server) timeout-ms)))
    (and event (request-event->request-map server event))))

(defun respond (server request response)
  (ffi-server-respond (server-pointer server) (gethash :request-id request) response))

(defun %invoke-handler (server request handler)
  (let ((*current-server* server)
        (*current-request* request)
        (lparallel:*kernel* (server-application-kernel server)))
    (funcall handler request)))

(defun handle-next-request (server &key (timeout-ms 1000))
  (let ((request (wait-request server :timeout-ms timeout-ms)))
    (when request
      (let* ((handler-id (gethash :%handler-id request))
             (handler (gethash handler-id (server-handlers server))))
        (unless handler
          (error 'http-library-error
                 :message (format nil "No Lisp handler registered for handler id ~A." handler-id)))
        (let ((response (handler-case
                            (%invoke-handler server request handler)
                          (condition (condition)
                            (%handler-error-response server condition request)))))
          (unless (deferred-response-p response)
            (respond server request response)))
        request))))

(defun %dispatch-worker-loop (server timeout-ms)
  (loop until (server-dispatch-stop-p server)
        do (handler-case
               (handle-next-request server :timeout-ms timeout-ms)
             (condition (condition)
               (%record-dispatch-error server condition)))))

(defun start-server-dispatch (server &key (workers *default-dispatch-workers*) (timeout-ms 100))
  (ensure-server-execution server)
  (unless (server-dispatch-running-p server)
    (let* ((kernel (%make-kernel workers "http-lisp-dispatch"))
           (channel (let ((lparallel:*kernel* kernel))
                      (lparallel:make-channel))))
      (setf (server-dispatch-kernel server) kernel
            (server-dispatch-channel server) channel
            (server-dispatch-stop-p server) nil
            (server-dispatch-running-p server) t)
      (loop repeat workers
            do
        (lparallel:submit-task channel
                               (lambda ()
                                 (%dispatch-worker-loop server timeout-ms))))))
  server)

(defun stop-server-dispatch (server &key (wait t))
  (setf (server-dispatch-stop-p server) t)
  (when (server-dispatch-kernel server)
    (%end-kernel (server-dispatch-kernel server) :wait wait))
  (setf (server-dispatch-kernel server) nil
        (server-dispatch-channel server) nil
        (server-dispatch-running-p server) nil)
  server)
