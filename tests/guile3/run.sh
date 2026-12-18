#!/bin/zsh
# Run one of the test scripts in this folder in TeXmacs, on one or both builds.
#
#   tests/guile3/run.sh 3 modules        run modules.scm on the Guile 3 build
#   tests/guile3/run.sh 1.8 modules      the same on the Guile 1.8 build
#   tests/guile3/run.sh compare encoding run on both and show the differences
#
# Environment:
#   BUILD18, BUILD3     build folders (default: build and build-guile3)
#                       a folder with only a packaged TeXmacs.app will do too
#   NO_HOMEBREW=1       keep the Guile 3 run from reading Homebrew's files
#   PROGS               another TeXmacs folder to use instead of the builds' own
#   GUILE_LIB18         folder with Guile 1.8's ice-9 (default: tm-guile188)
#   OUT                 results and settings (default: a new temporary folder)
#   TIMEOUT             seconds before a run is stopped (default: 120)
#   SHOW=1              open a real window instead of running offscreen
#   LOOK                look and feel to run with (such as macos; default: none)
#
# A script that calls (quit-TeXmacs) has to quit by itself, so that it can wait
# for events; after the others, TeXmacs quits at once.
#
# TeXmacs runs with its own empty home, cache and GnuPG folder in $OUT, and
# with a stand-in for macOS's "security" command, so it does not touch your
# settings, keys or keychain. Keep $OUT short: GnuPG's sockets go in there, and
# their paths cannot be longer than about 100 characters.

here=${0:A:h}; root=${here:h:h}
BUILD18=${BUILD18:-$root/build}; BUILD3=${BUILD3:-$root/build-guile3}
GUILE_LIB18=${GUILE_LIB18:-$root/tm-guile188}
[[ $# == 2 ]] || { sed -n '2,/^$/s/^# \{0,1\}//p' $0; exit 2 }
script=$2; [[ -f $script ]] || script=$here/$2.scm
[[ -f $script ]] || { echo "no such test: $2" >&2; exit 2 }
script=${script:A}; name=${script:t:r}
[[ -n $OUT ]] || OUT=$(mktemp -d /tmp/tmg3.XXXXXX)
mkdir -p $OUT; OUT=${OUT:A}
to=$(command -v timeout || command -v gtimeout)

run () { # version
  local b=$BUILD3; [[ $1 == 1.8 ]] && b=$BUILD18
  local progs=${PROGS:-$b/TeXmacs}
  [[ -d $progs ]] || progs=$b/TeXmacs.app/Contents/Resources/share/TeXmacs
  local d=$OUT/$1; mkdir -p $d/home $d/cache $d/files; mkdir -p -m 700 $d/gnupg
  mkdir -p $d/bin; cp $here/fake-security $d/bin/security
  for x in lp lpr open; do  # nothing gets printed or opened: note the call
    printf '#!/bin/sh\necho "%s $(head -c 5 "$1")" >> "$TEST_DIR/%s.log"\n' $x $x > $d/bin/$x
    chmod +x $d/bin/$x
  done
  local x; for x in $b/plugins/*/tm_*(N.); do ln -sf $x $d/bin/; done
  local p=$d/bin:$PATH
  if [[ $name == plugins ]]; then
    # Programs that do nothing, so that every plugin gets configured.
    mkdir -p $d/stubs
    for x in $(LC_ALL=C grep -rhoE 'url-exists-in-path\? "[^"]+"' $progs/plugins | cut -d'"' -f2 | sort -u) scilab math; do
      command -v $x > /dev/null || { printf '#!/bin/sh\nexit 0\n' > $d/stubs/$x; chmod +x $d/stubs/$x }
    done
    p=$p:$d/stubs
  fi
  [[ -n $LOOK ]] && mkdir -p $d/home/system &&
    print -r -- "(\"look and feel\" \"$LOOK\")" > $d/home/system/preferences.scm
  ( export TEXMACS_HOME_PATH=$d/home XDG_CACHE_HOME=$d/cache GNUPGHOME=$d/gnupg
    export TEXMACS_PATH=$progs TEST_DIR=$d/files TEST_LIB=$here
    export PATH=$p FAKE_KEYCHAIN=$d/keychain
    [[ $1 == 1.8 ]] && export GUILE_LOAD_PATH=$GUILE_LIB18
    [[ -z $SHOW ]] && export QT_QPA_PLATFORM=offscreen
    rm -rf $d/files/*(N) $d/keychain $d/home/{users,system/gnupg}
    # Without settings.scm TeXmacs opens its welcome page as on a first start;
    # the session test runs twice and needs a normal second start.
    [[ $name == session ]] || rm -f $d/home/system/settings.scm
    quit=(-q); grep -q quit-TeXmacs $script && quit=()  # quits by itself
    box=(); [[ -n $NO_HOMEBREW && $1 == 3 ]] && box=(sandbox-exec -p \
      '(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew"))')
    ${to:+$to} ${to:+${TIMEOUT:-120}} $box $b/TeXmacs.app/Contents/MacOS/TeXmacs \
      -x "(load \"$script\")" $quit > $d/$name.out 2> $d/$name.err )
  local rc=$?
  for h in $d/home/**/(gnupg|wallet)(N/); do gpgconf --homedir $h --kill all 2> /dev/null; done
  # The tests write to stderr. Leave out startup messages and module warnings,
  # and use the same names for the folders of both versions.
  LC_ALL=C grep -av "^WARNING:\|^TeXmacs\]\|^TEXMACS_PATH\|guile hooks\|^Alternative pattern\|^qt\.\|This plugin does not\|overrides core binding\|imported from both" \
    $d/$name.err | LC_ALL=C sed "s|$d|DIR|g; s|$progs|TEXMACS|g" > $d/$name.txt
  return $rc
}

case $1 in
  1.8|3) run $1; rc=$?; cat $OUT/$1/$name.txt; echo "exit code $rc, results in $OUT"; exit $rc;;
  compare)
    run 1.8 & x=$!; run 3 & y=$!  # at the same time, in separate folders
    wait $x; a=$?; wait $y; b=$?
    LC_ALL=C diff -a $OUT/1.8/$name.txt $OUT/3/$name.txt && echo "same results"
    echo "exit codes: 1.8 $a, 3 $b; results in $OUT";;
  *) echo "first argument: 1.8, 3 or compare" >&2; exit 2;;
esac
