;; Real Scheme, Python and shell sessions.
(load (string-append (getenv "TEST_LIB") "/common.scm"))
(define (feed-all l)
  (if (null? l)
      (begin (out "done" #t) (quit-TeXmacs))
      (with (lan in) (car l)
        (silent-feed lan "default" in
                     (lambda (x)
                       (out (list lan in) x)
                       ;; only after this command has left the queue
                       (delayed (:pause 50) (feed-all (cdr l))))
                     '()))))
(delayed
  (:pause 1000)
  (feed-all
    '(("scheme" "(* 6 7)")
      ("scheme" "(string-append \"Caf\" \"x\")")
      ("python" "1+2")
      ("python" "a=[i*i for i in range(5)]")
      ("python" "a")
      ("python" (document "def f(x):" "    return x+1" "" "f(41)"))
      ("python" "'Caf\xe9 '+chr(0x4e2d)+chr(0x3b1)")
      ("python" "1/0")
      ("shell" "echo hello $((6*7))")
      ("shell" "printf 'Caf\\303\\251 \\344\\270\\255\\n'"))))
