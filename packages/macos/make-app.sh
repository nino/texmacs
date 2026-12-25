#!/bin/zsh
# Turn a CMake build into a TeXmacs.app that runs without Homebrew.
#
#   packages/macos/make-app.sh BUILD-FOLDER NEW-APP
#
# for instance
#
#   packages/macos/make-app.sh build-guile3 build-guile3/distr/TeXmacs.app
#
# The app contains Qt, the other libraries, TeXmacs' own files and Guile. For
# Guile 3, its Scheme files and their compiled versions go into
# share/guile, where TeXmacs looks for them (see guile_tm.cpp). TeXmacs' own
# Scheme files are compiled too, so that the first start is not slower than
# the next ones (see guile-cache.scm).
# The app is signed for this Mac only ("ad hoc").

set -e
[[ $# == 2 && -x $1/TeXmacs.app/Contents/MacOS/TeXmacs ]] ||
  { sed -n '2,/^$/s/^# \{0,1\}//p' $0; exit 2 }
root=${0:A:h:h:h}; build=${1:A}; app=${2:A}
[[ ! -e $app ]] || { echo "$app exists already" >&2; exit 1 }
setting () { sed -n "s/^$1:[A-Z]*=//p" $build/CMakeCache.txt }
qt=$(setting Qt6_DIR); qt=${qt%/lib/cmake/Qt6}
tmp=$(mktemp -d); tmp=${tmp:A}; log=$tmp/log; done=
trap '[[ -n $done ]] || rm -rf $app; rm -rf $tmp' EXIT  # leave no half app

mkdir -p ${app:h}
ditto $build/TeXmacs.app $app
res=$app/Contents/Resources; tm=$res/share/TeXmacs
mkdir -p $tm
cp $root/packages/macos/PkgInfo $app/Contents/
cp $root/packages/macos/{Assets.car,TeXmacs-document.icns} $res/
ditto $root/src/Plugins/Cocoa/English.lproj $res/English.lproj
rsync -a --exclude CMakeFiles --exclude CMakeLists.txt \
  --exclude cmake_install.cmake --exclude /compiled $build/TeXmacs/ $tm/
for x in $build/plugins/*/tm_*(N*); do  # compiled programs of plugins
  mkdir -p $tm/plugins/${x:h:t}/bin; cp $x $tm/plugins/${x:h:t}/bin/
done

if [[ $(setting SCHEME_IMPL) == (embedded18|tm-guile188) ]]; then
  rsync -a $root/tm-guile188/ice-9 $tm/progs/
else
  scheme=$(pkg-config --variable=pkgdatadir guile-3.0)/3.0
  compiled=$(pkg-config --variable=libdir guile-3.0)/guile/3.0/ccache
  [[ -f $scheme/ice-9/boot-9.scm && -f $compiled/ice-9/boot-9.go ]] ||
    { echo "Guile's files are not in $scheme and $compiled" >&2; exit 1 }
  mkdir -p $res/share/guile
  # with their times: Guile ignores compiled files older than the source
  rsync -a --chmod=u+w $scheme/ $res/share/guile/scheme/
  rsync -a --chmod=u+w $compiled/ $res/share/guile/compiled/
fi

$qt/bin/macdeployqt $app -always-overwrite > $log 2>&1 || { cat $log; exit 1 }
# TeXmacs does not use these, and they need libraries macdeployqt cannot find
rm -rf $app/Contents/PlugIns/{imageformats/libqpdf.dylib,platforminputcontexts} \
  $app/Contents/Frameworks/{QtPdf,QtVirtualKeyboard,QtVirtualKeyboardQml}.framework

# Find libraries in the app only: macdeployqt leaves Homebrew's folder in place
for x in $(otool -l $app/Contents/MacOS/TeXmacs |
             awk '$1 == "path" { print $2 }' | sort -u); do
  install_name_tool -delete_rpath $x $app/Contents/MacOS/TeXmacs 2> /dev/null
done
install_name_tool -add_rpath @executable_path/../Frameworks \
  $app/Contents/MacOS/TeXmacs 2> /dev/null

# For running without a window, as the tests in tests/guile3 do
offscreen=$app/Contents/PlugIns/platforms/libqoffscreen.dylib
cp $qt/share/qt/plugins/platforms/libqoffscreen.dylib $offscreen
chmod u+w $offscreen
for x in $(otool -L $offscreen | awk 'NR > 2 && $1 ~ "^(/opt|/usr/local|@rpath)/" { print $1 }'); do
  case $x in
    *.framework/*) y=${x:h:h:h:t}/${x#*.framework/};;
    *) y=${x:t};;
  esac
  install_name_tool -change $x @rpath/$y $offscreen 2> /dev/null
done

# Every library has to be in the app or part of the system. The first line for
# a library is its own name, which does not matter.
bad=$(otool -L $app/Contents/MacOS/*(.) $tm/plugins/*/bin/tm_*(N.) \
        $app/Contents/{Frameworks,PlugIns}/**/*(.) 2> /dev/null |
      awk -v app=$app '
        /^[^ \t].*:$/ { file= substr ($0, 1, length ($0) - 1); next }
        /^\t/ {
          lib= $1; n= split (lib, l, "/"); m= split (file, f, "/")
          if (l[n] == f[m] || lib ~ "^/(usr/lib|System)/") next
          path= lib; dir= file; sub ("/[^/]*$", "", dir)
          sub ("^@executable_path", app "/Contents/MacOS", path)
          sub ("^@rpath", app "/Contents/Frameworks", path)
          sub ("^@loader_path", dir, path)
          if (lib !~ "^@" || system ("test -e \"" path "\""))
            print "  " file ": " lib
        }')
rpaths=$(otool -l $app/Contents/MacOS/TeXmacs | awk '$1 == "path" { print $2 }')
[[ $rpaths == @executable_path/../Frameworks ]] ||
  bad+="  search path of the program: $rpaths"
[[ -z $bad ]] || { echo "libraries missing from the app:\n$bad" >&2; exit 1 }

codesign --force --deep -s - $app 2> $log || { cat $log; exit 1 }

if [[ -d $res/share/guile ]]; then  # compile TeXmacs' Scheme files
  ( export TEXMACS_HOME_PATH=$tmp/home XDG_CACHE_HOME=$tmp/cache
    export TEXMACS_PATH=$tm SIGNATURE_FILE=$tmp/signature
    export QT_QPA_PLATFORM=offscreen
    $app/Contents/MacOS/TeXmacs -x \
      "(load \"$root/packages/macos/compile-scheme.scm\")" -q ) > $log 2>&1 || true
  [[ -s $tmp/signature ]] ||
    { tail -30 $log; echo "cannot compile the Scheme files" >&2; exit 1 }
  grep -a "^not compiled" $log || true
  ditto $tmp/cache/guile/ccache/*/texmacs$tm $tm/compiled
  cp $tmp/signature $tm/compiled/

  # The environments of the usual styles, which take up to a second to compute
  mkdir -p $tmp/home2 $tm/compiled/styles
  ( export TEXMACS_HOME_PATH=$tmp/home2 TEXMACS_PATH=$tm
    export QT_QPA_PLATFORM=offscreen
    $app/Contents/MacOS/TeXmacs -x \
      "(load \"$root/packages/macos/compute-styles.scm\")" -q ) > $log 2>&1 || true
  cp $tmp/home2/system/cache/__*__ $tm/compiled/styles/ ||
    { tail -30 $log; echo "cannot compute the styles" >&2; exit 1 }
  LC_ALL=C sed -i '' "s|$tm/|@TEXMACS_PATH@/|g" $tm/compiled/styles/*  # the app can move
  if grep -alF -e $tmp -e $app $tm/compiled/styles/*; then
    echo "these styles depend on where they were computed" >&2; exit 1
  fi
  codesign --force --deep -s - $app 2> $log || { cat $log; exit 1 }
fi

codesign --verify --deep --strict $app
done=1
echo "$app: $(du -sh $app | cut -f1)"
