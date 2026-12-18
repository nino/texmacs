;; Copying a selection builds LaTeX and HTML environment patches (exec_latex,
;; exec_html). Every name in them must be a string, or stree->tree reports
;; "Invalid scheme tree" in the Convert errors (seen on double-click, Guile 3).
;; Expect: no non-symbols, no bad names, and "convert errors after copy (tuple)".
(load (string-append (getenv "TEST_LIB") "/common.scm"))
(use-modules (convert latex tmtex) (convert html tmhtml-expand))
(define (bad-names patch)
  (list-filter (cdr patch)
               (lambda (x) (not (and (pair? x) (string? (cadr x)))))))
(define m (resolve-module '(convert latex tmtex)))
(define (in-tmtex name) (module-ref m name))
(define (non-strings l) (list-filter l (lambda (x) (not (string? x)))))
(define (non-symbols l) (list-filter l (lambda (x) (not (symbol? x)))))
(catch #t
  (lambda ()
    (let* ((t (stree->tree '(document "hello")))
           (st (tree->stree t))
           (logic-first-list (in-tmtex 'logic-first-list))
           (q (lambda (name) (query (cons name '('first 'second))))))
      (for (name '(tmtex-primitives% tmtex-extra-methods% tmtex-tmstyle%))
        (with l (q name)
          (out (string-append "query " (symbol->string name) " length")
               (length l))
          (out "  first answers" (list-head l (min 3 (length l))))
          (out "  odd answers"
               (list-filter l (lambda (b) (not (symbol? (assoc-ref b 'first))))))))
      (out "latex-tag% non-symbols"
           (non-symbols (logic-apply-list '(latex-tag%))))
      (out "latex-symbol% non-symbols"
           (non-symbols (logic-apply-list '(latex-symbol%))))
      (out "user-defs" ((in-tmtex 'collect-user-defs) st))
      (out "user-macros" ((in-tmtex 'collect-user-macros) st))
      (try "tmtex patch bad names" (bad-names (tmtex-env-patch t '())))
      (try "tmhtml patch bad names" (bad-names (tmhtml-env-patch)))
      ;; what a double click does: select a word and copy it
      (tree-assign (buffer-tree) (stree->tree '(document "hello")))
      (clear-debug-messages)
      (selection-set (append (tree->path (buffer-tree)) '(0 0))
                     (append (tree->path (buffer-tree)) '(0 5)))
      (cpp-clipboard-copy "primary")
      (out "convert errors after copy"
           (tree->stree (get-debug-messages "convert-error" 20)))))
  (lambda (k . a) (out "ERROR" (list k a))))
