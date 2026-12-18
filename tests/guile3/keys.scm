;; Word and line deletion keys of the Mac OS look and feel.
;; Run with LOOK=macos tests/guile3/run.sh 3 keys
(define (say . l) (for-each (lambda (x) (display x (current-error-port))) l) (newline (current-error-port)))
(define (doc) (tree->stree (buffer-tree)))
(define (at . l) (append (tree->path (buffer-tree)) l))
(define (reset!)
  (tree-assign (buffer-tree) (stree->tree '(document "")))
  (go-to (at 0 0)))
(define (press . keys) (for-each key-press keys))
(define (check name expect)
  (with got (doc)
    (say (if (== got expect) "PASS " "FAIL ") name " " got)))
(catch #t
  (lambda ()
    (say "LOOK " (look-and-feel))
    ;; option-backspace removes words
    (reset!) (insert "hello big world")
    (press "A-backspace") (check "word 1" '(document "hello big "))
    (press "A-backspace") (check "word 2" '(document "hello "))
    (press "A-backspace") (check "word 3" '(document ""))
    ;; option-delete removes the next word
    (reset!) (insert "one two three") (go-to (at 0 4))
    (press "A-delete") (check "next word" '(document "one  three"))
    ;; it stops at a tag, then removes it like backspace does
    (reset!)
    (tree-assign (buffer-tree)
                 (stree->tree '(document (concat "aa " (strong "bold") "tail end"))))
    (go-to (at 0 2 8))
    (press "A-backspace")
    (check "before tag 1" '(document (concat "aa " (strong "bold") "tail ")))
    (press "A-backspace")
    (check "before tag 2" '(document (concat "aa " (strong "bold"))))
    (press "A-backspace") (say "INFO at tag " (doc))
    ;; a selection is removed as with backspace
    (reset!) (insert "abc def") (selection-set (at 0 1) (at 0 3))
    (press "A-backspace") (check "selection" '(document "a def"))
    ;; command-backspace and command-delete remove up to the line's ends
    (reset!) (insert "first line") (insert-return) (insert "second line")
    (update-current-buffer)
    (press "M-left") (say "INFO cmd-left moves to " (cursor-path))
    (go-to (at 1 11))
    (press "M-backspace") (check "line start" '(document "first line" ""))
    (reset!) (insert "abc def") (update-current-buffer) (go-to (at 0 3))
    (press "M-delete") (check "line end" '(document "abc"))
    ;; in math
    (reset!) (make 'math) (insert "abc+def")
    (press "A-backspace") (say "INFO math " (doc))
    ;; escape option-backspace removes the surrounding tag
    (reset!) (insert "x ") (make 'strong) (insert "bold")
    (press "escape" "A-backspace") (check "structure" '(document "x bold"))
    (say "INFO menu shortcut "
         (kbd-find-inv-binding '(remove-structure-upwards)))
    (say "INFO kill-paragraph shortcut "
         (kbd-find-inv-binding '(kill-paragraph))))
  (lambda (k . a) (say "TEST-ERROR " k " " a)))
