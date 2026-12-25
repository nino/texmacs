;; Load every Scheme module of TeXmacs and its plug-ins, so that guile-cache.scm
;; compiles them all, and note which files they were compiled from.
;; Run by make-app.sh, which puts the result into the app.
(use-modules (ice-9 ftw))
(define root (string-append (canonicalize-path (getenv "TEXMACS_PATH")) "/"))

(define files '())
(for-each
  (lambda (dir)
    (ftw (string-append root dir)
         (lambda (f st flag)
           (if (and (eq? flag 'regular) (string-suffix? ".scm" f))
               (set! files (cons f files)))
           #t)))
  '("progs" "plugins"))

(define (module-name-of f)
  (call-with-input-file f
    (lambda (p)
      (set-port-encoding! p "ISO-8859-1")
      (let loop ()
        (let ((x (catch #t (lambda () (read p)) (lambda e (eof-object)))))
          (cond ((eof-object? x) #f)
                ((and (pair? x) (eq? (car x) 'texmacs-module)) (cadr x))
                (else (loop))))))))

(for-each
  (lambda (f)
    (and-let* ((m (module-name-of f)))
      (catch #t
        (lambda () (resolve-interface m))
        (lambda (key . args)  ; will be compiled when it is first used, if ever
          (format (current-error-port) "not compiled: ~a: ~s~%" f
                  (cons key args))))))
  (sort files string<?))

(call-with-output-file (getenv "SIGNATURE_FILE")
  (lambda (port) (write (tm-cache-signature root) port)))
