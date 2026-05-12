(load (merge-pathnames "common.lisp" (make-pathname :name nil :type nil :defaults *load-truename*)))

#+quicklisp
(ql:quickload :cl-who :silent t)
#-quicklisp
(error "Quicklisp is required for this example because it quickloads CL-WHO inline.")

(in-package #:http-lisp-examples)

(defparameter *websocket-page-script*
  "const log = document.getElementById('messages');
const input = document.getElementById('message');
const button = document.getElementById('send');
const status = document.getElementById('status');
const socket = new WebSocket(`ws://${location.host}/ws`);

function append(kind, text) {
  const item = document.createElement('article');
  item.className = kind === 'server' ? 'message is-link' : 'message is-light';
  const body = document.createElement('div');
  body.className = 'message-body';
  const label = document.createElement('strong');
  label.textContent = kind;
  body.append(label, `: ${text}`);
  item.appendChild(body);
  log.appendChild(item);
}

socket.addEventListener('open', () => {
  status.textContent = 'connected';
  status.className = 'tag is-success';
});

socket.addEventListener('close', () => {
  status.textContent = 'closed';
  status.className = 'tag is-light';
});

socket.addEventListener('message', event => append('server', event.data));

button.addEventListener('click', () => {
  const text = input.value || 'hello';
  append('client', text);
  socket.send(text);
  input.value = '';
});

input.addEventListener('keydown', event => {
  if (event.key === 'Enter') button.click();
});")

(defun render-websocket-shell ()
  (cl-who:with-html-output-to-string (out nil :prologue "<!doctype html>" :indent t)
    (:html :lang "en"
     (:head
      (:meta :charset "utf-8")
      (:meta :name "viewport" :content "width=device-width, initial-scale=1")
      (:title "http-lisp WebSocket + Bulma")
      (:link :rel "icon" :href "data:,")
      (:link :rel "stylesheet" :href "https://cdn.jsdelivr.net/npm/bulma@1.0.2/css/bulma.min.css"))
     (:body
      (:section :class "hero is-primary"
       (:div :class "hero-body"
        (:div :class "container"
         (:p :class "title" "WebSocket echo")
         (:p :class "subtitle" "Bulma page rendered by CL-WHO; WebSocket events handled by http-lisp."))))
      (:main :class "section"
       (:div :class "container"
        (:div :class "columns is-centered"
         (:div :class "column is-two-thirds"
          (:div :class "box"
           (:div :class "level"
            (:div :class "level-left"
             (:p :class "title is-5" "Connection"))
            (:div :class "level-right"
             (:span :id "status" :class "tag is-warning" "connecting")))
           (:div :class "field has-addons"
            (:div :class "control is-expanded"
             (:input :id "message" :class "input" :type "text" :placeholder "Type a WebSocket message"))
            (:div :class "control"
             (:button :id "send" :class "button is-link" "Send")))
           (:div :id "messages" :class "content"))))))
      (:script (cl-who:str *websocket-page-script*))))))

(defun websocket-page (request)
  (declare (ignore request))
  (html-response (render-websocket-shell)))

(defun websocket-echo-handler (request)
  (let ((websocket (request-websocket request)))
    (run-blocking-task
     (lambda ()
       (handler-case
           (loop for message = (websocket-wait websocket :timeout-ms 30000)
                 while message
                 until (eq (getf message :kind) :close)
                 do (case (getf message :kind)
                      (:text (websocket-send-text websocket (format nil "echo:~A" (getf message :data))))
                      (:binary (websocket-send-binary websocket (getf message :data)))))
         (http-library-error () nil))))
    (accept-websocket request)))

(let* ((server (start-server
                :bind "127.0.0.1:3012"
                :routes (list
                         (route :get "/" #'websocket-page :name :home)
                         (route :get "/ws" #'websocket-echo-handler :name :websocket)))))
  (format t "~&Open: http://127.0.0.1:3012/~%")
  (run-until-interrupted server))
