;; Plugins: load every file, compare how each one is configured and what it
;; would send to its program.
;; run.sh provides empty stand-ins for the programs that are not installed.
(load (string-append (getenv "TEST_LIB") "/common.scm"))

;; load all modules
(use-modules (ice-9 ftw))
(define root (string-append (getenv "TEXMACS_PATH") "/plugins/"))
(define files '())
(ftw root (lambda (f st flag) (if (and (eq? flag 'regular) (string-suffix? ".scm" f)) (set! files (cons f files))) #t))
(define (module-name-of f)
  (call-with-input-file f
    (lambda (p)
      (if (defined? 'set-port-encoding!) (set-port-encoding! p "ISO-8859-1"))
      (let ((x (catch #t (lambda () (read p)) (lambda e #f))))
        (and (pair? x) (eq? (car x) 'texmacs-module) (cadr x))))))
(lazy-plugin-force)
(define ok 0)
(for-each
  (lambda (f)
    (let ((m (module-name-of f)))
      (if m (catch #t (lambda () (resolve-interface m) (set! ok (+ ok 1)))
                   (lambda e (out "LOAD-FAIL" (list (substring f (string-length root) (string-length f)) e)))))))
  (sort files string<?))
(out "modules loaded" ok)

;; configuration
(define plugins (declared-plugins))
(out "plugins" plugins)
(out "sessions" (session-list))
(out "scripts" (scripts-list))
(define samples
  '("1+1" "" "x;" "a<less>b" "Caf\xe9 <alpha>"
    (document "a=1" "print(a)")
    (math (concat (frac "a" "b+1") "+" (sqrt "x") "+" (rsup "2")))
    (math (concat "x" (rsub "1") "*<alpha><leqslant><pi><infty>"))
    (math (concat (around* "(" (concat "a" (rsup "n")) ")") "<times>sin<space>x"))
    (math (matrix (tformat (table (row (cell "1") (cell "2")) (row (cell "3") (cell "4"))))))
    (math (concat (big "sum") (rsub "i=1") (rsup "n") "i"))))
(for-each
  (lambda (p)
    (try (list p 'config)
         (list (ahash-ref plugin-data-table p) (ahash-ref connection-varlist p)
                      (map (lambda (v) (connection-info p v)) (or (ahash-ref connection-varlist p) '()))
                      (connection-get-handlers p) (session-name p) (scripts-name p)
                      (plugin-supports-completions? p) (plugin-supports-input-done? p)
                      (plugin-approx-command-ref p) (plugin-supports-math-input-ref p)))
    (try (list p 'command) (format-command p "some command"))
    (for-each
      (lambda (t)
        (try (list p t) (plugin-serialize p t))
        (if (func? t 'math)
            (try (list p 'math t) (plugin-math-input (list 'tuple p (cadr t))))))
      samples))
  plugins)

;; menus and preferences
(for-each
  (lambda (p)
    (try (list p 'session-menu)
         (begin (init-env "prog-language" p)
                (length (menu-expand '(horizontal (link texmacs-menu))))))
    (if (plugin-has-preferences? p)
        (try (list p 'preferences)
             (begin (top-window (lambda () (plugin-preferences-widget p)) p) 'ok))))
  plugins)
