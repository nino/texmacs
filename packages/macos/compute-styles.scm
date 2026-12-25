;; Compute the environments of the usual document styles, which TeXmacs then
;; keeps in system/cache of its home folder (see new_style.cpp).
;; Run by make-app.sh, which puts the result into the app.
(for-each
  (lambda (style)
    (let ((name (string-append "$TEXMACS_HOME_PATH/system/tmp/" style ".tm")))
      (string-save (string-append "<TeXmacs|" (texmacs-version) ">\n\n"
                                  "<style|" style ">\n\n<\\body>\n  x\n</body>\n")
                   (string->url name))
      (load-buffer (string->url name) :strict)
      (get-env "font-base-size")))
  '("generic" "article" "book" "letter" "beamer" "seminar" "poster" "exam"
    "course" "tmarticle" "tmbook" "tmconf" "tmdoc" "tmmanual" "tmweb"
    "browser" "source" "amsart" "acmart" "elsarticle" "aps" "aip" "llncs"
    "svjour" "ieeetran" "ieeeconf"))
