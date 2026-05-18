;;;; tracing.lisp

(in-package #:http-lisp)

(defvar *trace-dispatch-kernel* nil)
(defvar *trace-dispatch-channel* nil)
(defvar *trace-dispatch-stop-p* nil)
(defvar *trace-dispatch-error* nil)
(defvar *current-trace-span* nil)

(defun start-tracing (&key (filter "info") env-var regex (capacity 16384) (overflow-policy :drop-newest) (capture :all) include-current-spans fmt (fmt-output :stderr) dispatch-workers handler)
  (ffi-tracing-install :filter filter
                       :env-var env-var
                       :regex regex
                       :capacity capacity
                       :overflow-policy overflow-policy
                        :capture capture
                        :include-current-spans include-current-spans
                        :fmt fmt
                        :fmt-output fmt-output)
  (when (or dispatch-workers handler)
    (start-trace-dispatch (or handler (lambda (record) (declare (ignore record))))
                          :workers (or dispatch-workers 1)))
  (tracing-state))

(defun stop-tracing ()
  (stop-trace-dispatch)
  (ffi-tracing-stop))

(defun tracing-state ()
  (ffi-tracing-state))

(defun tracing-running-p ()
  (getf (tracing-state) :running-p))

(defun tracing-installed-p ()
  (getf (tracing-state) :installed-p))

(defun set-tracing-filter (filter &key regex)
  (ffi-tracing-set-filter filter :regex regex))

(defun poll-trace-record ()
  (ffi-trace-poll))

(defun wait-trace-record (&key (timeout-ms 1000))
  (ffi-trace-wait timeout-ms))

(defun poll-trace-output ()
  (ffi-trace-output-poll))

(defun wait-trace-output (&key (timeout-ms 1000))
  (ffi-trace-output-wait timeout-ms))

(defun %trace-parent-span-id (parent)
  (etypecase parent
    (null nil)
    (integer parent)
    (trace-span (trace-span-id parent))))

(defun current-trace-span ()
  *current-trace-span*)

(defun current-trace-span-id ()
  (%trace-parent-span-id *current-trace-span*))

(defmacro with-current-trace-span (span &body body)
  `(let ((*current-trace-span* ,span))
     ,@body))

(defun trace-event (level name &key (target "http_lisp.lisp") (parent *current-trace-span*) fields)
  (ffi-trace-event level
                   name
                   :target target
                    :parent-span-id (%trace-parent-span-id parent)
                    :fields fields))

(defun make-trace-span (name &key (level :info) (target "http_lisp.lisp") (parent *current-trace-span*) follows-from fields)
  (let* ((pointer (ffi-trace-span-new level
                                       name
                                       :target target
                                       :parent-span-id (%trace-parent-span-id parent)
                                       :follows-span-id (%trace-parent-span-id follows-from)
                                       :fields fields))
          (id (ffi-trace-span-id pointer)))
    (make-instance 'trace-span :pointer pointer :id id)))

(defun trace-span-record (span fields)
  (unless (trace-span-closed-p span)
    (ffi-trace-span-record (trace-span-pointer span) fields))
  span)

(defun trace-current-span-record (fields)
  (let ((span (current-trace-span)))
    (unless (typep span 'trace-span)
      (error 'http-library-error :message "There is no current trace span to record fields on."))
    (trace-span-record span fields)))

(defun trace-span-enter (span)
  (when (trace-span-closed-p span)
    (error 'http-library-error :message "Cannot enter a closed trace span."))
  (make-instance 'trace-span-entry
                 :pointer (ffi-trace-span-enter (trace-span-pointer span))))

(defun trace-span-exit (entry)
  (unless (trace-span-entry-closed-p entry)
    (ffi-trace-span-exit (trace-span-entry-pointer entry))
    (setf (trace-span-entry-closed-p entry) t))
  nil)

(defun trace-span-close (span)
  (unless (trace-span-closed-p span)
    (ffi-trace-span-close (trace-span-pointer span))
    (setf (trace-span-closed-p span) t))
  nil)

(defmacro with-trace-span ((name &key (level :info) (target "http_lisp.lisp") (parent nil parent-supplied-p) follows-from fields) &body body)
  (let ((span-var (gensym "SPAN-"))
        (entry-var (gensym "ENTRY-")))
    `(let* ((,span-var (make-trace-span ,name
                                        :level ,level
                                        :target ,target
                                        :parent ,(if parent-supplied-p parent '*current-trace-span*)
                                        :follows-from ,follows-from
                                        :fields ,fields))
            (,entry-var (trace-span-enter ,span-var)))
       (unwind-protect
            (let ((*current-trace-span* ,span-var))
              ,@body)
         (trace-span-exit ,entry-var)
         (trace-span-close ,span-var)))))

(defun %trace-dispatch-loop (function timeout-ms)
  (loop until *trace-dispatch-stop-p*
        do (handler-case
               (let ((record (wait-trace-record :timeout-ms timeout-ms)))
                 (when record
                   (funcall function record)))
             (condition (condition)
               (setf *trace-dispatch-error* condition)))))

(defun start-trace-dispatch (function &key (workers 1) (timeout-ms 100))
  (stop-trace-dispatch)
  (let* ((kernel (%make-kernel workers "http-lisp-trace"))
         (channel (let ((lparallel:*kernel* kernel))
                    (lparallel:make-channel))))
    (setf *trace-dispatch-kernel* kernel
          *trace-dispatch-channel* channel
          *trace-dispatch-stop-p* nil
          *trace-dispatch-error* nil)
    (loop repeat workers
          do (lparallel:submit-task channel
                                    (lambda ()
                                      (%trace-dispatch-loop function timeout-ms))))
    t))

(defun stop-trace-dispatch (&key (wait t))
  (setf *trace-dispatch-stop-p* t)
  (when *trace-dispatch-kernel*
    (%end-kernel *trace-dispatch-kernel* :wait wait))
  (setf *trace-dispatch-kernel* nil
        *trace-dispatch-channel* nil)
  nil)
