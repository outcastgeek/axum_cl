;;;; helpers.lisp

(in-package #:http-lisp)

(defun make-response (&key (status 200) headers body)
  (let ((response (make-hash-table :test 'eq)))
    (setf (gethash :status response) status
          (gethash :headers response) (or headers (make-hash-table :test 'equal)))
    (when body
      (setf (gethash :body response) body))
    response))

(defun %ensure-header-table (map)
  (or (gethash :headers map)
      (setf (gethash :headers map) (make-hash-table :test 'equal))))

(defun %header-name (name)
  (string-downcase (string name)))

(defun request-header (request name &optional default)
  (gethash (%header-name name) (%ensure-header-table request) default))

(defun response-header (response name &optional default)
  (gethash (%header-name name) (%ensure-header-table response) default))

(defun (setf response-header) (value response name &optional default)
  (declare (ignore default))
  (setf (gethash (%header-name name) (%ensure-header-table response)) value))

(defun %append-response-header (response name value)
  (let* ((headers (%ensure-header-table response))
         (key (%header-name name))
         (current (gethash key headers)))
    (setf (gethash key headers)
          (cond
            ((null current) (list value))
            ((listp current) (append current (list value)))
            (t (list current value))))))

(defun %trim-ascii (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

(defun %split-string (string delimiter)
  (loop with start = 0
        for position = (position delimiter string :start start)
        collect (subseq string start position)
        while position
        do (setf start (1+ position))))

(defun %parse-cookie-header (header)
  (let ((cookies (make-hash-table :test 'equal)))
    (dolist (part (%split-string (or header "") #\;))
      (let* ((trimmed (%trim-ascii part))
             (equals (position #\= trimmed)))
        (when equals
          (setf (gethash (subseq trimmed 0 equals) cookies)
                (subseq trimmed (1+ equals))))))
    cookies))

(defun %request-cookies (request)
  (or (gethash :cookies request)
      (setf (gethash :cookies request)
            (%parse-cookie-header (request-header request "cookie" "")))))

(defun request-cookie (request name &optional default)
  (gethash (string name) (%request-cookies request) default))

(defun set-cookie (response name value &key path domain max-age expires secure http-only same-site)
  (let ((cookie (with-output-to-string (out)
                  (format out "~A=~A" name value)
                  (when path (format out "; Path=~A" path))
                  (when domain (format out "; Domain=~A" domain))
                  (when max-age (format out "; Max-Age=~A" max-age))
                  (when expires (format out "; Expires=~A" expires))
                  (when secure (write-string "; Secure" out))
                  (when http-only (write-string "; HttpOnly" out))
                  (when same-site (format out "; SameSite=~A" same-site)))))
    (%append-response-header response "set-cookie" cookie)
    response))

(defun request-body (request)
  (gethash :body request))

(defun request-json (request &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :json request)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Request does not contain a parsed JSON body.")))))

(defun request-cbor (request &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :cbor request)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Request does not contain a parsed CBOR body.")))))

(defun request-messagepack (request &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :messagepack request)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Request does not contain a parsed MessagePack body.")))))

(defun request-jsonl (request &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :jsonl request)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Request does not contain a parsed JSONL body.")))))

(defun request-ndjson (request &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :ndjson request)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Request does not contain a parsed NDJSON body.")))))

(defun response-body (response)
  (gethash :body response))

(defun (setf response-body) (value response)
  (setf (gethash :body response) value))

(defun response-json (response &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :json response)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Response does not contain a parsed JSON body.")))))

(defun response-cbor (response &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :cbor response)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Response does not contain a parsed CBOR body.")))))

(defun response-messagepack (response &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :messagepack response)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Response does not contain a parsed MessagePack body.")))))

(defun response-jsonl (response &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :jsonl response)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Response does not contain a parsed JSONL body.")))))

(defun response-ndjson (response &optional (default nil default-p))
  (multiple-value-bind (value present-p) (gethash :ndjson response)
    (cond
      (present-p value)
      (default-p default)
      (t (error 'http-library-error :message "Response does not contain a parsed NDJSON body.")))))

(defun make-json-response (value &key (status 200) headers)
  (let ((response (make-response :status status :headers headers :body (json-body value))))
    (setf (response-header response "content-type") "application/json")
    response))

(defun make-cbor-response (value &key (status 200) headers)
  (let ((response (make-response :status status :headers headers :body (cbor-body value))))
    (setf (response-header response "content-type") "application/cbor")
    response))

(defun make-messagepack-response (value &key (status 200) headers)
  (let ((response (make-response :status status :headers headers :body (messagepack-body value))))
    (setf (response-header response "content-type") "application/msgpack")
    response))

(defun make-jsonl-response (value &key (status 200) headers)
  (let ((response (make-response :status status :headers headers :body (jsonl-body value))))
    (setf (response-header response "content-type") "application/jsonl")
    response))

(defun make-ndjson-response (value &key (status 200) headers)
  (let ((response (make-response :status status :headers headers :body (ndjson-body value))))
    (setf (response-header response "content-type") "application/x-ndjson")
    response))

(defun %byte-vector-to-string (vector)
  (coerce (loop for octet across vector collect (code-char octet)) 'string))

(defun read-request-body (request &key (as :bytes))
  (let ((body (request-body request)))
    (ecase as
      (:raw body)
      (:bytes (cond
                ((null body) (make-array 0 :element-type '(unsigned-byte 8)))
                ((typep body '(vector (unsigned-byte 8))) body)
                ((stringp body)
                 (let ((bytes (make-array (length body) :element-type '(unsigned-byte 8))))
                   (loop for char across body
                         for index from 0
                         do (setf (aref bytes index) (char-code char)))
                   bytes))
                (t body)))
      (:string (cond
                 ((null body) "")
                 ((stringp body) body)
                 ((typep body '(vector (unsigned-byte 8))) (%byte-vector-to-string body))
                 (t (princ-to-string body))))
      (:stream body))))

(defun %hex-value (char)
  (cond
    ((digit-char-p char 16))
    (t nil)))

(defun %percent-decode (string)
  (with-output-to-string (out)
    (loop with length = (length string)
          for index = 0 then next-index
          while (< index length)
          for char = (char string index)
          for next-index = (1+ index)
          do (cond
               ((and (char= char #\%)
                     (< (+ index 2) length)
                     (%hex-value (char string (1+ index)))
                     (%hex-value (char string (+ index 2))))
                (write-char (code-char (+ (* 16 (%hex-value (char string (1+ index))))
                                          (%hex-value (char string (+ index 2)))))
                            out)
                (setf next-index (+ index 3)))
               ((char= char #\+) (write-char #\Space out))
               (t (write-char char out))))))

(defun %parse-urlencoded (string)
  (let ((params (make-hash-table :test 'equal)))
    (dolist (pair (%split-string (or string "") #\&))
      (unless (string= pair "")
        (let* ((equals (position #\= pair))
               (name (%percent-decode (if equals (subseq pair 0 equals) pair)))
               (value (%percent-decode (if equals (subseq pair (1+ equals)) "")))
               (current (gethash name params)))
          (setf (gethash name params)
                (cond
                  ((null current) (list value))
                  (t (append current (list value))))))))
    params))

(defun request-query-params (request)
  (or (gethash :query-params request)
      (setf (gethash :query-params request)
            (%parse-urlencoded (gethash :query-string request "")))))

(defun query-params (request name)
  (gethash (string name) (request-query-params request)))

(defun query-param (request name &optional default)
  (let ((values (query-params request name)))
    (if values (first values) default)))

(defun request-form-params (request)
  (or (gethash :form-params request)
      (setf (gethash :form-params request)
            (%parse-urlencoded (read-request-body request :as :string)))))

(defun form-params (request name)
  (gethash (string name) (request-form-params request)))

(defun form-param (request name &optional default)
  (let ((values (form-params request name)))
    (if values (first values) default)))

(defun %safe-child-path (root relative)
  (let* ((root-path (truename root))
         (candidate (merge-pathnames relative root-path))
         (candidate-truename (probe-file candidate)))
    (unless candidate-truename
      (error 'http-library-error :message (format nil "Static file does not exist: ~A" candidate)))
    (let ((root-string (namestring root-path))
          (candidate-string (namestring candidate-truename)))
      (unless (and (<= (length root-string) (length candidate-string))
                   (string= root-string candidate-string :end2 (length root-string)))
        (error 'http-library-error :message "Static file path escapes configured root.")))
    candidate-truename))

(defun %content-type-for-path (path)
  (let ((type (string-downcase (or (pathname-type path) ""))))
    (cond
      ((string= type "html") "text/html")
      ((string= type "css") "text/css")
      ((string= type "js") "application/javascript")
      ((string= type "json") "application/json")
      ((string= type "txt") "text/plain")
      ((string= type "png") "image/png")
      ((or (string= type "jpg") (string= type "jpeg")) "image/jpeg")
      (t "application/octet-stream"))))

(defun %read-file-byte-range (path start end)
  (with-open-file (stream path :direction :input :element-type '(unsigned-byte 8))
    (let* ((length (file-length stream))
           (actual-end (min (or end (1- length)) (1- length)))
           (count (max 0 (1+ (- actual-end start))))
           (bytes (make-array count :element-type '(unsigned-byte 8))))
      (file-position stream start)
      (read-sequence bytes stream)
      (values bytes length actual-end))))

(defun %file-etag (path)
  (with-open-file (stream path :direction :input :element-type '(unsigned-byte 8))
    (format nil "\"~X-~X\"" (file-length stream) (or (file-write-date path) 0))))

(defun %rfc-1123-date-from-universal-time (universal-time)
  (multiple-value-bind (second minute hour date month year day daylight-p zone)
      (decode-universal-time universal-time 0)
    (declare (ignore daylight-p zone))
    (format nil "~A, ~2,'0D ~A ~4,'0D ~2,'0D:~2,'0D:~2,'0D GMT"
            (aref #("Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun") day)
            date
            (aref #("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec") (1- month))
            year hour minute second)))

(defun %parse-byte-range (range-header)
  (when (and range-header
             (> (length range-header) 6)
             (string= range-header "bytes=" :end1 6 :end2 6))
    (let* ((range (subseq range-header 6))
           (dash (position #\- range)))
      (when dash
        (let ((start (subseq range 0 dash))
              (end (subseq range (1+ dash))))
          (when (> (length start) 0)
            (values (parse-integer start :junk-allowed t)
                    (and (> (length end) 0)
                         (parse-integer end :junk-allowed t)))))))))

(defun static-file-response (path &key request content-type)
  (let* ((etag (%file-etag path))
         (last-modified-time (file-write-date path))
         (last-modified (and last-modified-time
                              (%rfc-1123-date-from-universal-time last-modified-time))))
    (if (and request (string= (request-header request "if-none-match" "") etag))
        (let ((response (make-response :status 304)))
          (setf (response-header response "etag") etag)
          response)
        (multiple-value-bind (range-start range-end)
            (%parse-byte-range (and request (request-header request "range")))
          (multiple-value-bind (body total-length actual-end)
              (if range-start
                  (%read-file-byte-range path range-start range-end)
                  (let ((body (%read-file-bytes path)))
                    (values body (length body) nil)))
            (let ((response (make-response :status (if range-start 206 200) :body body)))
              (setf (response-header response "content-type")
                    (or content-type (%content-type-for-path path))
                    (response-header response "etag") etag
                    (response-header response "content-length") (princ-to-string (length body)))
              (when last-modified
                (setf (response-header response "last-modified") last-modified))
              (when range-start
                (setf (response-header response "content-range")
                      (format nil "bytes ~A-~A/~A" range-start actual-end total-length)))
              response))))))

(defun directory-static-handler (root &key (path-param "path"))
  (lambda (request)
    (let* ((params (gethash :path-params request))
           (relative (gethash path-param params))
           (path (%safe-child-path root relative)))
      (static-file-response path :request request))))
