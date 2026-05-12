(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

#+quicklisp
(ql:quickload :cl-who :silent t)
#-quicklisp
(error "Quicklisp is required for this example because it quickloads CL-WHO inline.")

(in-package #:http-lisp-examples)

(defun render-managed-shell (server)
  (cl-who:with-html-output-to-string (out nil :prologue "<!doctype html>" :indent t)
    (:html :lang "en"
     (:head
      (:meta :charset "utf-8")
      (:meta :name "viewport" :content "width=device-width, initial-scale=1")
      (:title "http-lisp Managed Execution")
      (:link :rel "icon" :href "data:,")
      (:link :rel "stylesheet" :href "https://cdn.jsdelivr.net/npm/bulma@1.0.2/css/bulma.min.css")
      (:script :src "https://unpkg.com/htmx.org@2.0.4"))
     (:body
      (:section :class "hero is-success"
       (:div :class "hero-body"
        (:div :class "container"
         (:p :class "title" "Managed Common Lisp execution")
         (:p :class "subtitle" "Dispatch, application work, and blocking work use separate library-managed pools."))))
      (:main :class "section"
       (:div :class "container"
        (:div :class "columns"
         (:div :class "column is-one-third"
          (:div :class "box"
           (:p :class "title is-5" "Try the safe paths")
           (:div :class "buttons are-medium"
            (:button :class "button is-primary is-fullwidth"
                     :hx-get (url-for server :parallel)
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Application parallelism")
            (:button :class "button is-link is-fullwidth"
                     :hx-get (url-for server :deferred)
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Deferred response")
            (:button :class "button is-warning is-fullwidth"
                     :hx-get (url-for server :blocking)
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Blocking task pool"))))
         (:div :class "column"
          (:div :id "result" :class "box"
           (:p :class "heading" "Ready")
           (:p :class "title is-4" "No ad-hoc threads required")
           (:p :class "content" "Handlers can use lparallel or respond-later without touching the HTTP dispatch pool."))))))))))

(defun render-managed-card (&key eyebrow title body kind)
  (cl-who:with-html-output-to-string (out nil :prologue nil :indent t)
    (:div :id "result" :class (format nil "box has-background-~A-light" (or kind "primary"))
     (:p :class "heading" (cl-who:str eyebrow))
     (:p :class "title is-4" (cl-who:str title))
     (:p :class "content" (cl-who:str body)))))

(defun managed-page (request)
  (html-response (render-managed-shell (gethash :server request))))

(defun managed-parallel (request)
  (declare (ignore request))
  (let ((left (lparallel:future
                (sleep 0.2)
                "left branch"))
        (right (run-application-task
                (lambda ()
                  (sleep 0.2)
                  "right branch"))))
    (html-response
     (render-managed-card
      :eyebrow "application kernel"
      :title "Parallel work completed"
      :body (format nil "~A and ~A ran on the application pool, not the HTTP dispatch pool."
                    (lparallel:force left)
                    (await-task right))
      :kind "primary"))))

(defun managed-deferred (request)
  (respond-later
   request
   (lambda ()
     (sleep 1)
     (html-response
      (render-managed-card
       :eyebrow "deferred response"
       :title "The dispatch worker was released"
       :body "respond-later sent this response from the managed application pool after the handler returned."
       :kind "link")))))

(defun managed-blocking (request)
  (respond-later
   request
   (lambda ()
     (sleep 1)
     (html-response
      (render-managed-card
       :eyebrow "blocking pool"
       :title "Blocking work isolated"
       :body "This simulated blocking operation ran on the blocking pool, separate from dispatch and CPU/application work."
       :kind "warning")))
   :pool :blocking))

(let* ((routes (list
                (route :get "/" #'managed-page :name :home)
                (route :get "/parallel" #'managed-parallel :name :parallel)
                (route :get "/deferred" #'managed-deferred :name :deferred)
                (route :get "/blocking" #'managed-blocking :name :blocking)))
       (server (start-server :bind "127.0.0.1:3013"
                             :routes routes
                             :dispatch-workers 2
                             :application-workers 4
                             :blocking-workers 4)))
  (format t "~&Open: http://127.0.0.1:3013/~%")
  (run-until-interrupted server))
