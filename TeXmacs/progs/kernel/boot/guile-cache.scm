
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; MODULE      : guile-cache.scm
;; DESCRIPTION : cache compiled Scheme files (Guile 2+ only)
;; COPYRIGHT   : (C) 2026  the TeXmacs authors
;;
;; This software falls under the GNU general public license version 3 or later.
;; It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
;; in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; TeXmacs files cannot go through Guile's own compiler: it expands a whole
;; file before running any of it, but TeXmacs macros (tm-define-macro,
;; tm-menu, ...) are created at run time and used further down the same file,
;; and many macros read tables that earlier forms fill in.
;;
;; So TeXmacs files are loaded as the interpreter would: each form is
;; expanded and then run before the next one is read.  The expanded forms are
;; kept, and when the whole file has loaded they are compiled together and
;; written to a cache.  Later startups load the compiled file instead, which
;; skips both expansion and interpretation.
;;
;; A cached file is used only if it is newer than its source and if no Scheme
;; file of TeXmacs has changed since, as a change to a macro anywhere can change
;; how other files expand.  Set TEXMACS_GUILE_CACHE=0 to turn the cache off.

(define tm-cache-core-primitive-load primitive-load)
(define tm-cache-core-primitive-load-path primitive-load-path)

(define tm-cache-enabled?
  (not (equal? (getenv "TEXMACS_GUILE_CACHE") "0")))
(define tm-cache-trace?
  (not (not (getenv "TEXMACS_GUILE_CACHE_TRACE"))))
;; Optimization level (TEXMACS_GUILE_CACHE_OPT, default 1): -O2 compiles
;; several times slower and is not noticeably faster at startup
(define (tm-cache-optimization-level)
  (let ((n (string->number (or (getenv "TEXMACS_GUILE_CACHE_OPT") ""))))
    (if (and n (<= 0 n 3)) n 1)))
(define tm-cache-dir
  (string-append %compile-fallback-path "/texmacs"))

;; Only TeXmacs' own files go through the cache; Guile's come compiled
(define tm-cache-roots
  (let loop ((l (list (getenv "TEXMACS_PATH") (getenv "TEXMACS_HOME_PATH"))))
    (cond ((null? l) '())
          ((and (car l) (false-if-exception (canonicalize-path (car l))))
           => (lambda (dir) (cons (string-append dir "/") (loop (cdr l)))))
          (else (loop (cdr l))))))

;; Toplevel definitions must stay mutable: TeXmacs redefines and overloads
;; functions from other modules
(fluid-set! (parameter-fluid user-modules-declarative?) #f)

(define (tm-cache-log . l)
  (let ((p (current-error-port)))
    (display "TeXmacs] guile cache: " p)
    (for-each (lambda (x) (display x p)) l)
    (newline p)))

;; Some macros do work while they expand (filling tables, checking for
;; external tools); they call expansion-not-cacheable!, and the top-level form
;; that used them is cached as source, to be expanded again at every load.
(define tm-cache-uncacheable-count 0)
(define (tm-cache-expansion-not-cacheable!)
  (set! tm-cache-uncacheable-count (+ tm-cache-uncacheable-count 1)))

;; Describes the Scheme sources of TeXmacs and the version of Guile.  Comparing
;; times with the cache is not enough: a newly installed TeXmacs can be older
;; than what was cached for the previous one in the same place.
(define (tm-cache-signature)
  (let ((files 0) (size 0) (times 0) (newest 0))
    (define (scan dir depth)
      (let ((d (false-if-exception (opendir dir))))
        (when d
          (let loop ()
            (let ((e (readdir d)))
              (when (not (eof-object? e))
                (when (not (member e '("." "..")))
                  (let* ((f (string-append dir "/" e))
                         (s (false-if-exception (lstat f))))
                    (when s
                      (cond ((eq? (stat:type s) 'directory)
                             (if (> depth 0) (scan f (- depth 1))))
                            ((string-suffix? ".scm" e)
                             (set! files (+ files 1))
                             (set! size (+ size (stat:size s)))
                             (set! times (+ times (stat:mtime s)))
                             (set! newest (max newest (stat:mtime s))))))))
                (loop))))
          (closedir d))))
    (for-each (lambda (root)
                (scan (string-append root "progs") 10)
                (scan (string-append root "plugins") 10))
              tm-cache-roots)
    (object->string (list (version) files size times newest))))

(define (tm-cache-time file) ; in nanoseconds, 0 if there is no such file
  (let ((s (stat file #f)))
    (if s (+ (* (stat:mtime s) 1000000000) (stat:mtimensec s)) 0)))

;; The signature is kept in a file, rewritten when it changes: whatever was
;; cached before that is out of date
(define tm-cache-stamp #f)
(define (tm-cache-sources-stamp)
  (if (not tm-cache-stamp)
      (let ((file (string-append tm-cache-dir (if (null? tm-cache-roots) "/"
                                                  (car tm-cache-roots))
                                 "signature"))
            (sig (tm-cache-signature)))
        (when (not (equal? (false-if-exception
                            (call-with-input-file file read))
                           sig))
          (tm-cache-mkdir-p (dirname file))
          (false-if-exception
           (call-with-output-file file (lambda (port) (write sig port)))))
        (set! tm-cache-stamp (tm-cache-time file))))
  tm-cache-stamp)

(define (tm-cache-file file)
  (string-append tm-cache-dir (canonicalize-path file) ".go"))

(define (tm-cache-mkdir-p dir)
  (when (and (not (string-null? dir)) (not (file-exists? dir)))
    (tm-cache-mkdir-p (dirname dir))
    (false-if-exception (mkdir dir))))

(define (tm-cache-fresh? file go)
  (let ((t (tm-cache-time go)))
    (and (> t 0)
         (>= t (tm-cache-time file))
         (>= t (tm-cache-sources-stamp)))))

(define (tm-cache-write go code)
  (let ((tmp (string-append go ".tmp")))
    (tm-cache-mkdir-p (dirname go))
    (call-with-output-file tmp
      (lambda (port) ((@ (ice-9 binary-ports) put-bytevector) port code))
      #:binary #t)
    (rename-file tmp go)))

(define (tm-cache-compile file go forms)
  (catch #t
    (lambda ()
      (let* ((make-seq (@ (language tree-il) make-seq))
             (make-void (@ (language tree-il) make-void))
             (body (let join ((l forms))
                     (if (null? l) (make-void #f)
                         (make-seq #f (car l) (join (cdr l))))))
             (code ((@ (system base compile) compile)
                    body #:from 'tree-il #:to 'bytecode
                    #:env (current-module) #:warning-level 0
                    #:optimization-level (tm-cache-optimization-level))))
        (tm-cache-write go code)
        (if tm-cache-trace? (tm-cache-log "compiled " file))))
    (lambda (key . args)
      (tm-cache-log "cannot compile " file ": " key " " args))))

;; Code for (primitive-eval 'X)
(define (tm-cache-eval-later x)
  ((@ (language tree-il) make-call) #f
   ((@ (language tree-il) make-module-ref) #f '(guile) 'primitive-eval #t)
   (list ((@ (language tree-il) make-const) #f x))))

;; Load FILE form by form, as the interpreter does, keeping the expanded
;; forms, then compile them.
(define (tm-cache-load-and-compile file go)
  (let ((port (open-input-file file #:encoding "ISO-8859-1"))
        (start (current-module))
        (forms '()))
    (dynamic-wind
      (lambda () #f)
      (lambda ()
        (with-fluids ((current-reader #f))
          (let loop ()
            (let ((x (read port)))
              (when (not (eof-object? x))
                ;; c&e: run each part as soon as it is expanded, as the
                ;; interpreter does, and keep all of it, macros included
                (let* ((count tm-cache-uncacheable-count)
                       (e (macroexpand x 'c&e '(compile load))))
                  (set! forms
                        (cons (if (= count tm-cache-uncacheable-count) e
                                  (tm-cache-eval-later x))
                              forms)))
                (loop))))))
      (lambda () (close-port port)))
    (save-module-excursion
      (lambda ()
        (set-current-module start)
        (tm-cache-compile file go (reverse forms))))))

(define (tm-cache-load file)
  (let ((go (tm-cache-file file)))
    (if %load-hook (%load-hook file))
    (if (tm-cache-fresh? file go)
        ;; Not load-thunk-from-file: it maps constants read-only, but some
        ;; TeXmacs code modifies quoted lists, which works when interpreted
        (let ((code (call-with-input-file go
                      (@ (ice-9 binary-ports) get-bytevector-all)
                      #:binary #t)))
          (((@ (system vm loader) load-thunk-from-memory) code)))
        (tm-cache-load-and-compile file go))))

(define (tm-cache-own-file? file)
  (and (string-suffix? ".scm" file)
       (let ((file (false-if-exception (canonicalize-path file))))
         (and file
              (or-map (lambda (root) (string-prefix? root file))
                      tm-cache-roots)))))

(define (tm-cached-primitive-load file)
  (if (tm-cache-own-file? file)
      (tm-cache-load file)
      (tm-cache-core-primitive-load file)))

(define (tm-cached-primitive-load-path name . rest)
  (let ((file (%search-load-path name)))
    (if (and file (tm-cache-own-file? file))
        (tm-cache-load file)
        (apply tm-cache-core-primitive-load-path name rest))))

(when tm-cache-enabled?
  (set! primitive-load tm-cached-primitive-load)
  (set! primitive-load-path tm-cached-primitive-load-path))
