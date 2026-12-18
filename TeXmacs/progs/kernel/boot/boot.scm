
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; MODULE      : boot.scm
;; DESCRIPTION : some global variables, public macros, on-entry, on-exit and
;;               initialization of the TeXmacs module system
;; COPYRIGHT   : (C) 1999  Joris van der Hoeven
;;
;; This software falls under the GNU general public license version 3 or later.
;; It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
;; in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define texmacs-user (current-module))
(define temp-module (current-module))
(define temp-value #f)

(define (guile-a?) (equal? (scheme-dialect) "guile-a"))
(define (guile-b?) (equal? (scheme-dialect) "guile-b"))
(define (guile-c?) (equal? (scheme-dialect) "guile-c"))
(define (guile-d?) (equal? (scheme-dialect) "guile-d"))
(define (guile-b-c?) (or (guile-b?) (guile-c?)))
;; Macros that do work while expanding call this, so that Guile 2+ does not
;; cache their expansion (see guile-cache.scm)
(define (expansion-not-cacheable!)
  (if (guile-d?) (tm-cache-expansion-not-cacheable!)))
;; Guile 2+ does not keep the source of closures, which TeXmacs reads to find
;; menu balloons, shortcuts and check marks.  thunk/source makes a thunk that
;; remembers its source; procedure-source falls back to it.
(define-macro (thunk/source . body)
  (if (guile-d?)
      `(let ((p (lambda () ,@body)))
         (set-procedure-property! p 'tm-source '(lambda () ,@body))
         p)
      `(lambda () ,@body)))
(if (guile-d?)
    (let ((core-procedure-source procedure-source))
      (set! procedure-source
            (lambda (p)
              (or (procedure-property p 'tm-source)
                  (core-procedure-source p))))))
;; TeXmacs strings are byte strings (UTF-8 or TeXmacs' own encoding), one byte
;; per character in Guile 2+.  Guile 2+ changes the case of characters 128-255
;; as Latin-1 letters, which breaks multi-byte characters (string-downcase of
;; a UTF-8 "É" changes its first byte).  As in Guile 1.8, only change ASCII.
(define (ascii-upcase c)
  (if (and (char<=? #\a c) (char<=? c #\z))
      (integer->char (- (char->integer c) 32)) c))
(define (ascii-downcase c)
  (if (and (char<=? #\A c) (char<=? c #\Z))
      (integer->char (+ (char->integer c) 32)) c))
(if (guile-d?)
    (let ()
      (define (case-map f)
        (lambda (s . range)
          ;; Guile 3's substring needs a start index
          (string-map f (if (null? range) s (apply substring s range)))))
      (define (case-map! f)
        (lambda (s . range)
          (let ((start (if (pair? range) (car range) 0))
                (end (if (and (pair? range) (pair? (cdr range)))
                         (cadr range) (string-length s))))
            (do ((i start (+ i 1))) ((>= i end))
              (string-set! s i (f (string-ref s i)))))))
      (define (ci compare)
        (lambda l (apply compare (map (case-map ascii-downcase) l))))
      ;; (char-downcase stays: Guile 1.8 on macOS mapped Latin-1 there)
      (set! char-upcase ascii-upcase)
      (set! string-upcase (case-map ascii-upcase))
      (set! string-downcase (case-map ascii-downcase))
      (set! string-upcase! (case-map! ascii-upcase))
      (set! string-downcase! (case-map! ascii-downcase))
      (set! string-ci=? (ci string=?))
      (set! string-ci<? (ci string<?))
      (set! string-ci<=? (ci string<=?))
      (set! string-ci>? (ci string>?))
      (set! string-ci>=? (ci string>=?))))
;; lazy-catch was removed in Guile 2; with-throw-handler is its replacement
(define lazy-catch
  (if (guile-d?)
      (lambda (key thunk handler) (with-throw-handler key thunk handler))
      lazy-catch))
(if (guile-c?) (use-modules (ice-9 rdelim) (ice-9 pretty-print)))
;; Guile 2+: in the root module, so that every TeXmacs module sees them
;; (read-line in gpg-base and tm-print, pretty-print in save-object)
(if (guile-d?)
    (for-each (lambda (m) (module-use! (current-module) (resolve-interface m)))
              '((ice-9 rdelim) (ice-9 pretty-print))))
(define has-look-and-feel? (lambda (x) (== x "emacs")))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Redirect standard output
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define original-display display)
(define original-write write)

(define (display . l)
  "display one object on the standard output or a specified port."
  (if (or (null? l) (not (null? (cdr l))))
      (apply original-display l)
      (tm-output (display-to-string (car l)))))

(define (write . l)
  "write an object to the standard output or a specified port."
  (if (or (null? l) (not (null? (cdr l))))
      (apply original-write l)
      (tm-output (object->string (car l)))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Provide functions if not defined and public macros
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-macro (provide-public head . body)
  (if (or (and (symbol? head) (not (defined? head)))
	  (and (pair? head) (symbol? (car head)) (not (defined? (car head)))))
      `(define-public ,head ,@body)
      '(noop)))

;; Definitions inside (if ...) are not allowed in Guile 2+, so only the
;; non guile-a variant is kept (guile-a is Guile 1.4).
(define-macro (define-public-macro head . body)
  `(begin
     (define-macro ,(car head)
       (lambda ,(cdr head) ,@body))
     (export ,(car head))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; On-entry and on-exit macros
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define (quit-TeXmacs-scheme) (noop))

(define-macro (on-entry . cmd)
  `(begin ,@cmd))

(define-macro (on-exit . cmd)
  `(let ((previous quit-TeXmacs-scheme))
     (set! quit-TeXmacs-scheme (lambda () ,@cmd (previous)))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Module switching
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-macro (with-module module . body)
  `(begin
     (set! temp-module (current-module))
     (set-current-module ,module)
     ,@body
     (set-current-module temp-module)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Module handling
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-macro (import-from . modules)
  (if (guile-d?)
      `(use-modules ,@modules)
      `(process-use-modules
        (list ,@(map (lambda (m)
                       `(list ,@(compile-interface-spec m)))
                     modules)))))

(define-macro (inherit-modules . which-list)
  (if (guile-d?)
      ;; Guile 2+: attach each module's interface at run time, in order, so
      ;; that its macros are visible to the next module when it is compiled.
      ;; Everything imports the root module, so this makes the bindings
      ;; visible everywhere, as re-exporting them did in Guile 1.8.
      `(begin
         ,@(map (lambda (m)
                  `(let ((i (resolve-interface ',m)))
                     (module-use! (current-module) i)
                     (set! tm-inherited-interfaces
                           (append tm-inherited-interfaces (list i)))))
                which-list))
      (inherit-modules-1-8 which-list)))

;; Guile 2+: module imports are not transitive, so every TeXmacs module also
;; imports the interfaces inherited so far (see texmacs-module)
(define tm-inherited-interfaces '())

(define (inherit-modules-1-8 which-list)
  (define (module-exports which)
    (let* ((m (resolve-module which))
	   (m-public (if (guile-d?)
                         (module-public-interface m)
                         (module-ref m '%module-public-interface))))
      (module-map (lambda (sym var) sym) m-public)))
  (let ((l (apply append (map module-exports which-list))))
    `(begin
       (use-modules ,@which-list)
       (re-export ,@l))))

(define-macro (texmacs-module name . options)
  (define (transform action)
    (cond ((not (pair? action)) (noop))
	  ((equal? (car action) :use) (cons 'use-modules (cdr action)))
	  ((equal? (car action) :inherit) (cons 'inherit-modules (cdr action)))
	  ((equal? (car action) :export)
	   (display "Warning] The option :export is no longer supported\n")
	   (display "       ] Please use tm-define instead\n"))
	  (else '(noop))))
  (let ((l (map-in-order transform options)))
    (if (guile-b-c?)
	(set! l (cons `(module-use! (current-module) ,texmacs-user) l)))
    (if (guile-d?)
	(set! l (cons `(eval-when (expand load eval)
                         (use-modules (ice-9 curried-definitions))
                         (for-each (lambda (i) (module-use! (current-module) i))
                                   tm-inherited-interfaces)
                         ;; Look up names through the root module itself, not
                         ;; just its interface: it imports every module
                         ;; inherited later, so names defined in later modules
                         ;; resolve at run time, as in Guile 1.8
                         (module-use! (current-module) (resolve-module '(guile))))
                      l)))
    ;;(display "loading ") (display name) (display "\n")
    `(begin
       (define-module ,name)
       ,@l)))

(define-public (module-available? module-name)
  (catch #t
    (lambda () (resolve-interface module-name) #t)
    (lambda (key . args) #f)))

(define-public (module-provide m)
  (if (not (module-available? m)) (module-load m)))
