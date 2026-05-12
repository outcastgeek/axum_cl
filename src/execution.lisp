;;;; execution.lisp

(in-package #:http-lisp)

(defparameter *default-dispatch-workers* 2)
(defparameter *default-application-workers* 4)
(defparameter *default-blocking-workers* 8)

(defvar *current-server* nil)
(defvar *current-request* nil)

(defun current-server ()
  *current-server*)

(defun current-request ()
  *current-request*)

(defun %positive-worker-count (value name)
  (unless (and (integerp value) (plusp value))
    (error 'http-library-error
           :message (format nil "~A must be a positive integer, got ~S." name value)))
  value)

(defun %make-kernel (workers name)
  (lparallel:make-kernel (%positive-worker-count workers name)
                         :name name
                         :bindings `((*standard-output* . ,*standard-output*)
                                     (*error-output* . ,*error-output*))))

(defun ensure-server-execution (server &key application-workers blocking-workers)
  (unless (server-application-kernel server)
    (setf (server-application-kernel server)
          (%make-kernel (or application-workers *default-application-workers*)
                        "http-lisp-application")))
  (unless (server-blocking-kernel server)
    (setf (server-blocking-kernel server)
          (%make-kernel (or blocking-workers *default-blocking-workers*)
                        "http-lisp-blocking")))
  server)

(defun %execution-server (server)
  (or server
      *current-server*
      (error 'http-library-error
             :message "No HTTP server is available for this task. Pass :server or call from a request handler.")))

(defun %kernel-for-pool (server pool)
  (ensure-server-execution server)
  (ecase pool
    (:application (server-application-kernel server))
    (:blocking (server-blocking-kernel server))))

(defun %submit-task-to-pool (server pool function)
  (let* ((kernel (%kernel-for-pool server pool))
         (channel (let ((lparallel:*kernel* kernel))
                    (lparallel:make-channel))))
    (lparallel:submit-task
     channel
     (lambda ()
       (handler-case
           (funcall function)
         (condition (condition)
           (%record-dispatch-error server condition)
           (format *error-output* "~&HTTP Lisp ~A task failed: ~A~%" pool condition)
           (error condition)))))
    (make-instance 'async-task :channel channel :server server :pool pool)))

(defun run-application-task (function &key server)
  (%submit-task-to-pool (%execution-server server) :application function))

(defun run-blocking-task (function &key server)
  (%submit-task-to-pool (%execution-server server) :blocking function))

(defun await-task (task)
  (lparallel:receive-result (async-task-channel task)))

(defun try-await-task (task &key timeout-ms)
  (lparallel:try-receive-result (async-task-channel task)
                                :timeout (and timeout-ms (/ timeout-ms 1000.0))))

(defun %handler-error-response (server condition request)
  (if (server-error-handler server)
      (funcall (server-error-handler server) condition request)
      (make-response :status 500 :body "internal server error")))

(defun %record-dispatch-error (server condition)
  (setf (server-dispatch-error server) condition)
  condition)

(defun respond-later (request function &key server (pool :application))
  (let* ((server (%execution-server (or server (gethash :server request))))
         (request-id (gethash :request-id request)))
    (%submit-task-to-pool
     server
     pool
     (lambda ()
       (let ((*current-server* server)
             (*current-request* request)
             (lparallel:*kernel* (server-application-kernel server)))
         (handler-case
             (let ((response (funcall function)))
               (unless (deferred-response-p response)
                 (respond server request response)))
           (condition (condition)
             (handler-case
                 (respond server request (%handler-error-response server condition request))
               (condition (response-condition)
                 (%record-dispatch-error server response-condition))))))))
    (make-instance 'deferred-response :request-id request-id)))

(defun %end-kernel (kernel &key (wait t))
  (when kernel
    (let ((lparallel:*kernel* kernel))
      (lparallel:end-kernel :wait wait))))

(defun shutdown-server-execution (server &key (wait t))
  (%end-kernel (server-application-kernel server) :wait wait)
  (%end-kernel (server-blocking-kernel server) :wait wait)
  (setf (server-application-kernel server) nil
        (server-blocking-kernel server) nil)
  server)
