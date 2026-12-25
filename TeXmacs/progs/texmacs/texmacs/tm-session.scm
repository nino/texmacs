
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; MODULE      : tm-session.scm
;; DESCRIPTION : reopen the documents and windows of the previous session
;; COPYRIGHT   : (C) 2026  Nino Annighoefer
;;
;; This software falls under the GNU general public license version 3 or later.
;; It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
;; in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; When TeXmacs quits, the file shown in each window and the window's size
;; and position are written to $TEXMACS_HOME_PATH/system/session.scm.  The
;; file is also rewritten every few seconds when the session has changed, so
;; that the session survives a crash.  When TeXmacs is started without files
;; on the command line, the documents are opened again in windows with the
;; same geometry.  Only documents that are saved on disk are remembered.

(texmacs-module (texmacs texmacs tm-session)
  (:use (texmacs texmacs tm-files)))

(define-preferences
  ("restore session" "on" noop))

(define session-file "$TEXMACS_HOME_PATH/system/session.scm")

(define (restore-session?)
  (== (get-preference "restore session") "on"))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Saving the session
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define (same-url? u v)
  (and u v (== (url->string u) (url->string v))))

(define (session-file? u)
  (and (not (url-none? u))
       (not (url-scratch? u))
       (not (url-rooted-tmfs? u))
       (not (url-rooted-web? u))
       (url-exists? u)))

(define (window-entry win cur)
  (with buf (window-to-buffer win)
    (and (session-file? buf)
         `((file ,(url->string buf))
           (geometry ,(window-get-geometry-state win))
           ,@(if (same-url? win cur) '((current #t)) '())))))

(define (session-state)
  (with cur (current-window)
    (list-filter (map (cut window-entry <> cur) (window-list)) identity)))

(define session-written #f)
(define session-restored? #f)

(define (session-save)
  ;; Do not overwrite the previous session before it has been restored,
  ;; nor when the user switched the feature off.
  (when (and session-restored? (restore-session?))
    (let* ((state (session-state))
           (s (object->string state)))
      (when (!= s session-written)
        (string-save s session-file)
        (set! session-written s)))))

(define (session-save-safely)
  (catch #t session-save
    (lambda args
      (display* "TeXmacs] Could not save the session: " args "\n"))))

(on-exit (session-save-safely))

(define (session-start-autosave)
  ;; The first save waits, so that the restored windows have been shown and
  ;; the window that had focus has it again.
  (let ((first? #t))
    (exec-delayed-pause
      (lambda ()
        (if first? (set! first? #f) (session-save-safely))
        ;; A number asks exec-delayed-pause to call us again after that
        ;; many milliseconds
        5000))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Restoring the session
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define (session-load)
  (or (and (url-exists? session-file)
           (catch #t
             (lambda ()
               (with l (string->object (string-load session-file))
                 (and (list? l) l)))
             (lambda args #f)))
      '()))

(define (entry-ref e key)
  (with p (and (list? e) (assoc key e))
    (and (pair? p) (pair? (cdr p)) (cadr p))))

(define (entry-url e)
  (with s (entry-ref e 'file)
    (and (string? s) (string->url s))))

(tm-define (pristine-current-window?)
  (:synopsis "Does the current window show an empty, untouched new document?")
  (with buf (current-buffer)
    (and buf (url-scratch? buf)
         (not (buffer-modified? buf))
         (in? (tree->stree (buffer-get-body buf))
              '((document) (document ""))))))

(define (new-window-since before)
  (with l (list-filter (window-list)
                       (lambda (w) (not (list-any (cut same-url? w <>) before))))
    (and (nnull? l) (car l))))

(define (restore-entry e opened)
  ;; Opens the document of entry e and returns its window, or #f.
  (let* ((u (entry-url e))
         (g (entry-ref e 'geometry))
         (before (window-list)))
    (cond ((not (and u (session-file? u))) #f)
          ((and (buffer->window u) (nin? (url->string u) opened))
           ;; Already open, for instance because the operating system asked
           ;; to open this file at startup
           #f)
          (else
            (with win (and (pristine-current-window?) (current-window))
              (if win
                  (load-buffer u)
                  (begin
                    (load-buffer u :new-window)
                    (set! win (new-window-since before))))
              (when (and win (string? g))
                (window-set-geometry-state win g))
              win)))))

(define (restore-entries entries)
  (let ((opened '()) (focus #f))
    (for (e entries)
      (and-with win (restore-entry e opened)
        (set! opened (cons (url->string (entry-url e)) opened))
        (when (entry-ref e 'current)
          (set! focus win))))
    (when focus
      (window-focus focus)
      (when (> (length opened) 1)
        (window-raise focus)
        ;; Again when the windows have been shown, as each of them asked for
        ;; the keyboard focus
        (delayed (:pause 200) (window-raise focus))))))

(tm-define (restore-session-at-startup)
  (:synopsis "Reopen the documents and windows of the previous session")
  (when (restore-session?)
    (catch #t
      (lambda () (restore-entries (session-load)))
      (lambda args
        (display* "TeXmacs] Could not restore the session: " args "\n"))))
  (set! session-restored? #t)
  (session-start-autosave))

(tm-define (start-session-without-restore)
  (:synopsis "Remember the session without reopening the previous one")
  (set! session-restored? #t)
  (session-start-autosave))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Files that the operating system asks us to open (Finder, Dock, ...)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(tm-define (load-buffer-from-os u)
  (:synopsis "Open @u in the empty start window, or else in a new window")
  (cond ((buffer->window u) => window-focus)
        ((pristine-current-window?) (load-buffer u))
        (else (load-buffer u :new-window))))
