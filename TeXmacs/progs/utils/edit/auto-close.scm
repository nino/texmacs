
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; MODULE      : auto-close.scm
;; DESCRIPTION : quotes and auto-close brackets
;; COPYRIGHT   : (C) 2001  Joris van der Hoeven
;;
;; This software falls under the GNU general public license version 3 or later.
;; It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
;; in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(texmacs-module (utils edit auto-close))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; User preferences for quoting and bracket behaviour
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define quoting-style "default")
(define auto-close-brackets? #f)

(define (notify-quoting-style var val)
  (set! quoting-style val))

(define (notify-auto-close-brackets var val)
  (set! auto-close-brackets? (== val "on")))

(define-preferences
  ("text spacebar" "default" ignore)
  ("math spacebar" "default" ignore)
  ("automatic quotes" "default" notify-quoting-style)
  ("automatic brackets" "mathematics" notify-auto-close-brackets)
  ("use large brackets" "on" (lambda args (noop))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Quotes
;;
;; The " and ' keys insert an opening quote where a quotation can start (at
;; the start of a paragraph, or after a space, an opening bracket, a dash or
;; another opening quote) and a closing quote everywhere else.  With automatic
;; brackets on, an opening quote comes with its closing quote, and typing the
;; closing quote when it is the next character steps over it.
;;
;; The ' key inserts the apostrophe (U+2019) right after a letter, so that
;; "don't" never gets an opening quote or a pair.  In English the apostrophe
;; is also the closing single quote; in languages whose closing single quote
;; is another character, that one is used only while a single quotation is
;; open.  Strings are in the Cork encoding, in which the bytes 13-22 are
;; quotes and dashes: they are written below as (cork n).
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define (cork n) (string (integer->char n)))

(define (quote-language)
  (if (== quoting-style "default") (get-env "language") quoting-style))

;; Opening and closing double quotes, and what goes between them in a pair
(define (double-quotes lan)
  (cond ((== lan "none") (list "\"" "\""))
        ((== lan "danish") (list (cork 17) (cork 17)))
        ((== lan "dutch") (list (cork 18) (cork 17)))
        ((== lan "french") (list (string-append (cork 19) " ")
                                 (string-append " " (cork 20))))
        ((== lan "german") (list (cork 18) (cork 16)))
        ((== lan "spanish") (list (cork 19) (cork 20)))
        ((== lan "swiss") (list (cork 20) (cork 19)))
        ((== lan "polish") (list (cork 18) (cork 17)))
        (else (list (cork 16) (cork 17)))))

(define (single-quotes lan)
  (cond ((== lan "none") (list "'" "'"))
        ((== lan "danish") (list (cork 15) (cork 14)))
        ((== lan "french") (list (cork 14) (cork 15)))
        ((== lan "german") (list "<#201A>" "<#2018>"))
        ((== lan "swiss") (list (cork 15) (cork 14)))
        ((== lan "polish") (list "<#201A>" "<#2019>"))
        (else (list "<#2018>" "<#2019>"))))

(define apostrophe "<#2019>")

(define (quote-openers lan)
  (append (list " " "(" "[" "{" "-" "/" "\\" "<nbsp>"
                (cork 13) (cork 14) (cork 16) (cork 18) (cork 19)
                (cork 21) (cork 22) "`" "<#2018>" "<#201A>")
          (if (in? lan (list "british" "english" "none")) '() (list "'"))))

;; Can a quotation start at the cursor?
(define (quote-opens? lan)
  (with b (before-cursor)
    (or (not b) (and (string? b) (in? b (quote-openers lan))))))

(define (after-letter?)
  (with b (before-cursor)
    (and (string? b) (== (string-length b) 1)
         (with c (string-ref b 0)
           (or (char-alphabetic? c) (char-numeric? c)
               (>= (char->integer c) 128))))))

(define (insert-quote-pair open close)
  (insert-go-to (string-append open close) (list (string-length open))))

;; Insert close, or step over it if it is already the next thing.  The pairs
;; of French quotes have a space inside them, which is stepped over too.
(define (insert-quote-close close)
  (let* ((p (cursor-path*))
         (t (path->tree (cDr p)))
         (i (cAr p))
         (s (and (tree-atomic? t) (tree->string t)))
         (n (string-length close)))
    (if (and auto-close-brackets? s
             (<= (+ i n) (string-length s))
             (== (substring s i (+ i n)) close))
        (go-to (rcons (cDr p) (+ i n)))
        (insert close))))

(define (insert-quote-sub open close lan)
  (cond ((== lan "none") (insert open))
        ((not (quote-opens? lan)) (insert-quote-close close))
        (auto-close-brackets? (insert-quote-pair open close))
        (else (insert open))))

(tm-define (insert-quote)
  (with lan (quote-language)
    (with q (double-quotes lan)
      (insert-quote-sub (car q) (cadr q) lan))))

;; Is a single quotation open, between the start of the paragraph and the
;; cursor?  Only looks at the text around the cursor and its neighbours in
;; the same concat.
(define (open-before? s i open close)
  (let* ((o (string-search-backwards open i s))
         (c (string-search-backwards close i s)))
    (cond ((>= o 0) (or (< c 0) (< c o)))
          ((>= c 0) 'closed)
          (else #f))))

(define (single-quotation-open? open close)
  (let* ((p (cursor-path))
         (t (path->tree (cDr p)))
         (u (tree-up t)))
    (define (in-string x i)
      (and (tree-atomic? x) (open-before? (tree->string x) i open close)))
    (define (from k i)
      (with r (in-string (tree-ref u k) i)
        (cond ((== r 'closed) #f)
              (r #t)
              ((> k 0)
               (with y (tree-ref u (- k 1))
                 (from (- k 1) (if (tree-atomic? y)
                                   (string-length (tree->string y))
                                   0))))
              (else #f))))
    (if (and u (tree-is? u 'concat))
        (from (tree-index t) (cAr p))
        (== (in-string t (cAr p)) #t))))

(tm-define (insert-single-quote)
  (let* ((lan (quote-language))
         (q (single-quotes lan))
         (open (car q))
         (close (cadr q)))
    (cond ((== lan "none") (insert "'"))
          ((and (after-letter?)
                (or (== close apostrophe)
                    (not (single-quotation-open? open close))))
           (insert-quote-close apostrophe))
          (else (insert-quote-sub open close lan)))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Bracket routines
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(tm-define (make-bracket-open l r . opt)
  (let ((large? (== opt '(#t)))
	(sel? (selection-active-normal?)))
    (if auto-close-brackets?
	(begin
	  (if sel? (clipboard-cut "temp"))
	  (if large?
	      (insert-go-to `(concat (left ,l) (right ,r)) '(1 0))
	      (insert-go-to (string-append l r) (list (string-length l))))
	  (if sel? (clipboard-paste "temp")))
	(if large?
	    (insert `(left ,l))
	    (insert l)))))

(tm-define (make-separator sep . opt)
  (let ((large? (== opt '(#t))))
    (if large?
	(insert `(mid ,sep))
	(insert sep))))

(tm-define (make-bracket-close r l . opt)
  (let ((large? (== opt '(#t))))
    (if large?
	(insert `(right ,r))
	(insert r))))

(tm-define (test-matching-brackets?)
  (!= (get-preference "automatic brackets") "off"))

(tm-define (toggle-matching-brackets)
  (:check-mark "v" test-matching-brackets?)
  (set-preference "automatic brackets"
                  (if (== (get-preference "automatic brackets") "off")
                      "mathematics"
                      "off")))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Big operators
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(tm-define (make-big-operator op)
  (let ((sel? (selection-active-normal?)))
    (if (and auto-close-brackets? (!= op "."))
	(begin
	  (if sel? (clipboard-cut "temp"))
	  (insert-go-to `(concat (big ,op) (big ".")) '(1 0))
	  (if sel? (clipboard-paste "temp")))
	(insert `(big ,op)))))
