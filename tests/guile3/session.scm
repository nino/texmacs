;; Reopening the documents and windows of the previous session.
;; Run it twice with the same OUT folder:
;;   OUT=/tmp/tmsess tests/guile3/run.sh 3 session    (opens two documents, quits)
;;   OUT=/tmp/tmsess tests/guile3/run.sh 3 session    (checks what was reopened)
;; The documents are kept in TeXmacs's home folder, which run.sh keeps between
;; runs, and the session in $TEXMACS_HOME_PATH/system/session.scm.
(load (string-append (getenv "TEST_LIB") "/common.scm"))

(define home (getenv "TEXMACS_HOME_PATH"))
(define dir (string-append home "/session-test"))
(define session (string-append home "/system/session.scm"))
(define (doc name) (system->url (string-append dir "/" name)))
(define (name-of u) (url->string (url-tail u)))

(define (window-names)
  (map (lambda (w) (name-of (window-to-buffer w))) (window-list)))

;; Read now: TeXmacs rewrites the file once the session has been restored.
(define saved-session
  (and (file-exists? session)
       (string->object (string-load (system->url session)))))

(define (write-doc name text)
  (string-save (string-append "<TeXmacs|2.1>\n\n<\\body>\n  " text
                              "\n</body>\n")
               (doc name)))

(define (first-run)
  (system (string-append "mkdir -p '" dir "'"))
  (write-doc "one.tm" "First document")
  (write-doc "two.tm" "Second document")
  (write-doc "three.tm" "Third document")
  (load-buffer (doc "one.tm"))
  (open-buffer-in-window (doc "two.tm") (buffer-get (doc "two.tm"))
                         '(tuple "640" "480"))
  (delayed
    (:pause 1000)
    (out "first run: windows" (window-names))
    (out "first run: geometries saved"
         (map (lambda (w) (> (string-length (window-get-geometry-state w)) 0))
              (window-list)))
    (quit-TeXmacs)))

(define (second-run)
  (let* ((s saved-session)
         (entries (map (lambda (e) (cadr (assoc 'file e))) s)))
    (out "saved files" (map (lambda (f) (name-of (string->url f))) entries))
    (out "saved current" (map (lambda (e) (and (assoc 'current e) #t)) s))
    (out "second run: windows" (window-names))
    ;; Offscreen, Qt makes room for a title bar that is not there, and the
    ;; windows come back a little lower: only compare with real windows.
    (out "second run: same geometry as saved"
         (if (== (getenv "QT_QPA_PLATFORM") "offscreen")
             "not checked offscreen (use SHOW=1)"
             (map (lambda (w e)
                    (== (window-get-geometry-state w)
                        (cadr (assoc 'geometry e))))
                  (window-list) s)))
    (out "second run: current" (name-of (window-to-buffer (current-window))))
    ;; The operating system asks to open a document that is already open,
    ;; and then one that is not
    (load-buffer-from-os (doc "one.tm"))
    (out "open one.tm again" (window-names))
    (load-buffer-from-os (doc "three.tm"))
    (out "open three.tm" (window-names))
    (quit-TeXmacs)))

(delayed
  (:pause 1500)
  (if saved-session (second-run) (first-run)))
