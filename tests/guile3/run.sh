#!/bin/zsh
# Run one of the test scripts in this folder in TeXmacs, on one or both builds.
#
#   tests/guile3/run.sh 3 modules        run modules.scm on the Guile 3 build
#   tests/guile3/run.sh 1.8 modules      the same on the Guile 1.8 build
#   tests/guile3/run.sh compare encoding run on both and show the differences
#
# Environment:
#   BUILD18, BUILD3     build folders (default: build and build-guile3)
#   PROGS               another TeXmacs folder to use instead of the builds' own
#   GUILE_LIB18         folder with Guile 1.8's ice-9 (default: tm-guile188)
#   OUT                 results and settings (default: a new temporary folder)
#   TIMEOUT             seconds before a run is stopped (default: 300)
#   SHOW=1              open a real window instead of running offscreen
#   QUIT=0              let the script quit TeXmacs itself (no -q)
#   LOOK                look and feel to run with (such as macos; default: none)
#
# TeXmacs runs with its own empty home, cache and GnuPG folder in $OUT, so it
# does not touch your settings or keys.

here=${0:A:h}; root=${here:h:h}
BUILD18=${BUILD18:-$root/build}; BUILD3=${BUILD3:-$root/build-guile3}
GUILE_LIB18=${GUILE_LIB18:-$root/tm-guile188}
[[ $# == 2 ]] || { sed -n '2,/^$/s/^# \{0,1\}//p' $0; exit 2 }
script=$2; [[ -f $script ]] || script=$here/$2.scm
[[ -f $script ]] || { echo "no such test: $2" >&2; exit 2 }
script=${script:A}; name=${script:t:r}
[[ -n $OUT ]] || OUT=$(mktemp -d ${TMPDIR:-/tmp}/tm-guile3.XXXXXX)
mkdir -p $OUT; OUT=${OUT:A}
to=$(command -v timeout || command -v gtimeout)

run () { # version
  local b=$BUILD3; [[ $1 == 1.8 ]] && b=$BUILD18
  local q=-q; [[ $QUIT == 0 ]] && q=
  local d=$OUT/$1; mkdir -p $d/home $d/cache $d/files; mkdir -p -m 700 $d/gnupg
  [[ -n $LOOK ]] && mkdir -p $d/home/system &&
    print -r -- "(\"look and feel\" \"$LOOK\")" > $d/home/system/preferences.scm
  ( export TEXMACS_HOME_PATH=$d/home XDG_CACHE_HOME=$d/cache GNUPGHOME=$d/gnupg
    export TEXMACS_PATH=${PROGS:-$b/TeXmacs} ENC_DIR=$d/files TEST_DIR=$d/files
    export GUILE_AUTO_COMPILE=0
    [[ $1 == 1.8 ]] && export GUILE_LOAD_PATH=$GUILE_LIB18
    [[ -z $SHOW ]] && export QT_QPA_PLATFORM=offscreen
    rm -rf $d/files/*(N)
    ${to:+$to} ${to:+${TIMEOUT:-300}} $b/TeXmacs.app/Contents/MacOS/TeXmacs \
      -x "(load \"$script\")" ${q:+$q} > $d/$name.out 2> $d/$name.err )
  local rc=$?
  # The tests write to stderr. Leave out startup messages and module warnings,
  # and use the same names for the folders of both versions.
  LC_ALL=C grep -av "^WARNING:\|^TeXmacs\]\|^TEXMACS_PATH\|guile hooks\|^Alternative pattern\|^qt\.\|^This plugin does not" \
    $d/$name.err | LC_ALL=C sed "s|$d|DIR|g; s|$b|BUILD|g" > $d/$name.txt
  return $rc
}

case $1 in
  1.8|3) run $1; rc=$?; cat $OUT/$1/$name.txt; echo "exit code $rc, results in $OUT"; exit $rc;;
  compare)
    run 1.8; a=$?; run 3; b=$?
    LC_ALL=C diff -a $OUT/1.8/$name.txt $OUT/3/$name.txt && echo "same results"
    echo "exit codes: 1.8 $a, 3 $b; results in $OUT";;
  *) echo "first argument: 1.8, 3 or compare" >&2; exit 2;;
esac
