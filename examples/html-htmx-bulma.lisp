(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

#+quicklisp
(ql:quickload :cl-who :silent t)
#-quicklisp
(error "Quicklisp is required for this example because it quickloads CL-WHO inline.")

(in-package #:http-lisp-examples)

(defun example-time-string ()
  (multiple-value-bind (second minute hour date month year)
      (decode-universal-time (get-universal-time) 0)
    (format nil "~4,'0D-~2,'0D-~2,'0D ~2,'0D:~2,'0D:~2,'0D UTC"
            year month date hour minute second)))

(defun render-htmx-shell (server)
  (cl-who:with-html-output-to-string (out nil :prologue "<!doctype html>" :indent t)
    (:html :lang "en"
     (:head
      (:meta :charset "utf-8")
      (:meta :name "viewport" :content "width=device-width, initial-scale=1")
      (:title "http-lisp HTMX + Bulma")
      (:link :rel "icon" :href "data:,")
      (:link :rel "stylesheet" :href "https://cdn.jsdelivr.net/npm/bulma@1.0.2/css/bulma.min.css")
      (:script :src "https://unpkg.com/htmx.org@2.0.4"))
     (:body
      (:section :class "hero is-link"
       (:div :class "hero-body"
        (:div :class "container"
         (:p :class "title" "http-lisp HTML example")
         (:p :class "subtitle" "Bulma layout, CL-WHO rendering, and HTMX partial updates."))))
      (:main :class "section"
       (:div :class "container"
        (:div :class "columns"
         (:div :class "column is-one-third"
          (:div :class "box"
           (:h2 :class "title is-5" "Server features")
           (:p :class "content" "These controls call named routes and replace the result card with server-rendered HTML.")
           (:div :class "buttons"
            (:button :class "button is-primary"
                     :hx-get (url-for server :time-card)
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Refresh server time")
            (:button :class "button is-info"
                     :hx-get (url-for server :user-card :path-params '(("id" . 42)))
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Load route param")
            (:button :class "button is-danger is-light"
                     :hx-get (url-for server :handled-error)
                     :hx-target "#result"
                     :hx-swap "outerHTML"
                     "Exercise error handler")))
          (:div :class "box"
           (:h2 :class "title is-5" "HTMX form POST")
           (:form :hx-post (url-for server :echo-card)
                  :hx-target "#result"
                  :hx-swap "outerHTML"
            (:div :class "field"
             (:label :class "label" :for "message" "Message")
             (:div :class "control"
              (:input :id "message" :class "input" :type "text" :name "message"
                      :value "Hello from HTMX")))
            (:div :class "field"
             (:div :class "control"
              (:button :class "button is-link" :type "submit" "POST message"))))))
         (:div :class "column"
          (:div :id "result" :class "box"
           (:p :class "heading" "Initial state")
           (:p :class "title is-4" "Waiting for an HTMX request")
           (:p "Named route used for the route-param button: "
               (:code (cl-who:str (url-for server :user-card :path-params '(("id" . 42)))))))))))))))

(defun render-result-card (&key eyebrow title body kind)
  (cl-who:with-html-output-to-string (out nil :prologue nil :indent t)
    (:div :id "result" :class (format nil "box has-background-~A-light" (or kind "link"))
     (:p :class "heading" (cl-who:str eyebrow))
     (:p :class "title is-4" (cl-who:str title))
     (:p :class "content" (cl-who:str body)))))

(defun htmx-page (server)
  (html-response (render-htmx-shell server)))

(defun htmx-time-card (request)
  (declare (ignore request))
  (html-response
   (render-result-card :eyebrow "stream-safe server response"
                       :title (example-time-string)
                       :body "This fragment was rendered with CL-WHO and swapped by HTMX."
                       :kind "primary")))

(defun htmx-user-card (request)
  (let ((id (gethash "id" (gethash :path-params request))))
    (html-response
     (render-result-card :eyebrow "route params"
                         :title (format nil "User ~A" id)
                         :body "The route parameter came from the Rust route table and was handled in Lisp."
                         :kind "info"))))

(defun htmx-echo-card (request)
  (let ((message (or (form-param request "message") "")))
    (html-response
     (render-result-card :eyebrow "request body"
                         :title "POST received"
                         :body message
                         :kind "success"))))

(defun htmx-error-route (request)
  (declare (ignore request))
  (error "The example route failed on purpose."))

(let* ((routes (list
                (route :get "/" #'htmx-page :name :home)
                (route :get "/partials/time" #'htmx-time-card :name :time-card)
                (route :get "/partials/users/:id" #'htmx-user-card :name :user-card)
                (route :post "/partials/echo" #'htmx-echo-card :name :echo-card)
                (route :get "/partials/error" #'htmx-error-route :name :handled-error)))
       (server (start-server :bind "127.0.0.1:3010" :routes routes)))
  (use-middleware server
                  (lambda (next)
                    (lambda (request)
                      (let ((response (funcall next request)))
                        (setf (response-header response "x-example") "html-htmx-bulma")
                        response))))
  (set-error-handler server
                     (lambda (condition request)
                       (declare (ignore request))
                       (html-response
                        (render-result-card :eyebrow "error handler"
                                            :title "Handled failure"
                                            :body (format nil "~A" condition)
                                            :kind "danger")
                        :status 500)))
  (format t "~&Open: http://127.0.0.1:3010/~%")
  (run-until-interrupted server))
