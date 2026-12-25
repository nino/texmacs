
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; MODULE      : init-texmacs.scm
;; DESCRIPTION : This is the standard TeXmacs initialization file
;; COPYRIGHT   : (C) 1999  Joris van der Hoeven
;;
;; This software falls under the GNU general public license version 3 or later.
;; It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
;; in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(cond ((equal? (scheme-dialect) "guile-d")
       #t) ; no stack limit option in Guile 2+
      ((os-mingw?)
       (debug-set! stack 0))
      ((os-macos?)
       (debug-set! stack 2000000))
      (else
       (debug-set! stack 1000000)))

(define boot-start (texmacs-time))

;; Guile 2+: cache compiled versions of the Scheme files
(if (equal? (scheme-dialect) "guile-d")
    (primitive-load (url-concretize
                     "$TEXMACS_PATH/progs/kernel/boot/guile-cache.scm")))
;; The rest is in a file of its own, so that it comes from that cache too
(primitive-load (url-concretize "$TEXMACS_PATH/progs/init-texmacs-main.scm"))
