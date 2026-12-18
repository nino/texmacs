;; Edit a document, expand the menus and export to LaTeX and HTML.
(define (say . l) (for-each (lambda (x) (display x (current-error-port))) l) (newline (current-error-port)))
(catch #t
  (lambda ()
    (insert "Hello from compiled Guile 3: ")
    (make 'math)
    (insert "a")
    (make-script #t #t)   ; superscript
    (insert "2")
    (go-right)
    (insert "+b")
    (say "TREE " (tree->stree (buffer-tree)))
    (say "MENU " (length (menu-expand '(horizontal (link texmacs-menu)))))
    (say "OVERLOADS kbd-insert " (length (ahash-ref tm-defined-table 'kbd-insert)))
    (say "LATEX " (convert (buffer-tree) "texmacs-tree" "latex-snippet"))
    (say "HTML " (string-length (convert (buffer-tree) "texmacs-tree" "html-snippet"))))
  (lambda (k . a) (say "TEST-ERROR " k " " a)))
