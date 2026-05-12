(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

#+quicklisp
(ql:quickload :cl-who :silent t)
#-quicklisp
(error "Quicklisp is required for this example because it quickloads CL-WHO inline.")

(in-package #:http-lisp-examples)

(defun render-datastar-shell ()
  (cl-who:with-html-output-to-string (out nil :prologue "<!doctype html>" :indent t)
    (:html :lang "en"
     (:head
      (:meta :charset "utf-8")
      (:meta :name "viewport" :content "width=device-width, initial-scale=1")
      (:title "http-lisp Datastar SSE + Bulma")
      (:link :rel "icon" :href "data:,")
      (:link :rel "stylesheet" :href "https://cdn.jsdelivr.net/npm/bulma@1.0.2/css/bulma.min.css")
      (:script :type "module" :src "https://cdn.jsdelivr.net/gh/starfederation/datastar@v1.0.1/bundles/datastar.js"))
     (:body
      (:section :class "hero is-dark"
       (:div :class "hero-body"
        (:div :class "container"
         (:p :class "title" "Datastar over http-lisp streams")
         (:p :class "subtitle" "Server-sent events patch Bulma cards rendered by CL-WHO."))))
      (:main :class "section"
       (:div :class "container"
        (:div :class "columns is-centered"
         (:div :class "column is-two-thirds"
          (:div :class "box"
           (:p :class "content" "This example uses Datastar only. The /events response is text/event-stream and every DOM patch is generated with CL-WHO.")
           (:button :class "button is-warning is-medium"
                    :|data-on:click| "@get(\"/events\", {openWhenHidden: true})"
                    "Start live stream"))
          (:div :id "ticker" :class "box"
           (:p :class "heading" "Live status")
           (:p :class "title is-4" "Waiting for Datastar events")
           (:progress :class "progress is-small is-warning" :max "100" "0%"))))))))))

(defun render-ticker (index total)
  (let ((percent (round (* 100 (/ index total)))))
    (cl-who:with-html-output-to-string (out nil :prologue nil :indent t)
      (:div :id "ticker" :class "box"
       (:p :class "heading" "Live status")
       (:p :class "title is-4" (cl-who:str (format nil "Event ~A of ~A" index total)))
       (:p :class "content" "This card was morphed from a Datastar SSE patch.")
       (:progress :class "progress is-warning" :value percent :max "100"
                  (cl-who:str (format nil "~A%" percent)))))))

(defun split-lines (string)
  (loop with start = 0
        for position = (position #\Newline string :start start)
        collect (subseq string start position)
        while position
        do (setf start (1+ position))))

(defun datastar-patch-elements-event (html)
  (with-output-to-string (out)
    (write-line "event: datastar-patch-elements" out)
    (dolist (line (split-lines html))
      (format out "data: elements ~A~%" line))
    (terpri out)))

(defun datastar-page (request)
  (declare (ignore request))
  (html-response (render-datastar-shell)))

(defun datastar-events (request)
  (declare (ignore request))
  (let ((stream-id (make-http-stream))
        (total 5))
    (run-application-task
     (lambda ()
       (unwind-protect
            (dotimes (zero-based-index total)
              (let ((index (1+ zero-based-index)))
                (stream-write stream-id (datastar-patch-elements-event (render-ticker index total)))
                (sleep 1)))
         (stream-finish stream-id))))
    (event-stream-response (stream-body stream-id))))

(let* ((server (start-server
                :bind "127.0.0.1:3011"
                :routes (list
                         (route :get "/" #'datastar-page :name :home)
                         (route :get "/events" #'datastar-events :name :events)))))
  (format t "~&Open: http://127.0.0.1:3011/~%")
  (run-until-interrupted server))
