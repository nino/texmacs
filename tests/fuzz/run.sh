#!/usr/bin/env bash
# Run the TeXmacs libFuzzer targets.  See README.md.
#
#   tests/fuzz/run.sh [-t SECONDS] [-b BUILD_DIR] [TARGET ...]
#
# TARGET is a name like "xml" or "fuzz_xml"; the default is all targets.
# Each target runs for SECONDS (default 60).  The corpus each run grows is
# kept in BUILD_DIR/fuzz/corpus/TARGET, so later runs start where the last
# one stopped.  Inputs that crash or hang go to BUILD_DIR/fuzz/crashes/TARGET.
# The script exits with status 1 if any target found something.

set -u
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
secs=60
build="$root/build-fuzz"

while getopts "t:b:h" opt; do
  case "$opt" in
    t) secs="$OPTARG" ;;
    b) build="$(cd "$OPTARG" && pwd)" ;;
    *) sed -n '2,10p' "$0"; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

bin="$build/fuzz"
if [ ! -d "$bin" ]; then
  echo "No fuzz targets in $bin. Build them first:" >&2
  echo "  CC=clang CXX=clang++ cmake -S . -B build-fuzz -G Ninja -DTEXMACS_FUZZ=ON -DSCHEME_IMPL=guile3" >&2
  echo "  ninja -C build-fuzz fuzz" >&2
  exit 2
fi

if [ $# -eq 0 ]; then
  set -- $(cd "$bin" && ls fuzz_* | sed 's/^fuzz_//')
fi

# Copy FILE into DIR once per mode byte in MODES, prefixing that byte.  The
# targets that read a mode byte use it to choose an entry point.
add_with_modes () {
  local dir="$1" file="$2"; shift 2
  local base m
  base="$(basename "$file")"
  for m in "$@"; do
    { printf "\\x$(printf %02x "$m")"; cat "$file"; } > "$dir/$m-$base"
  done
}

# Some small files of a kind from the source tree, as extra seeds.
some_files () {
  local pattern="$1" max="$2"; shift 2
  find "$@" -name "$pattern" -size -8k -type f 2>/dev/null | sort | head -n "$max"
}

seed_corpus () {
  local t="$1" dir="$2" f
  mkdir -p "$dir"
  case "$t" in
    texmacs)
      cp "$here"/seeds/texmacs/* "$dir"/
      some_files '*.tm' 300 "$root/TeXmacs/doc" "$root/TeXmacs/packages" |
        while read -r f; do cp "$f" "$dir/$(echo "$f" | md5sum | cut -c1-12).tm"; done ;;
    scheme)
      cp "$here"/seeds/scheme/* "$dir"/
      some_files '*.scm' 200 "$root/TeXmacs/progs" |
        while read -r f; do cp "$f" "$dir/$(echo "$f" | md5sum | cut -c1-12).scm"; done ;;
    xml)
      for f in "$here"/seeds/xml/* $(some_files '*.svg' 30 "$root/TeXmacs/misc"); do
        add_with_modes "$dir" "$f" 0 1 2
      done ;;
    json)
      for f in "$here"/seeds/json/*; do add_with_modes "$dir" "$f" 0 1; done ;;
    encoding)
      for f in "$here"/seeds/encoding/* "$here"/seeds/texmacs/*; do
        add_with_modes "$dir" "$f" 0 1 2 3 4 5 12
      done ;;
    *)
      cp "$here"/seeds/"$t"/* "$dir"/ 2>/dev/null ;;
  esac
}

dict_for () {
  [ -f "$here/dicts/$1.dict" ] && echo "$here/dicts/$1.dict"
}

found=0
summary=""
for t in "$@"; do
  t="${t#fuzz_}"
  exe="$bin/fuzz_$t"
  if [ ! -x "$exe" ]; then
    echo "No such fuzz target: $exe" >&2
    exit 2
  fi
  corpus="$build/fuzz/corpus/$t"
  crashes="$build/fuzz/crashes/$t"
  mkdir -p "$crashes"
  [ -d "$corpus" ] || seed_corpus "$t" "$corpus"
  dict="$(dict_for "$t")"
  before=$(ls "$crashes" | wc -l)

  echo "=== $t ($secs s)"
  # -close_fd_mask=1: TeXmacs prints a crash report on stdout for every
  # input it rejects; drop that and keep libFuzzer's own output on stderr.
  ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=1}" \
  UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1}" \
  "$exe" "$corpus" \
    -max_total_time="$secs" -timeout=10 -rss_limit_mb=4096 -max_len=16384 \
    -close_fd_mask=1 -print_final_stats=1 \
    -artifact_prefix="$crashes/" ${dict:+-dict="$dict"} \
    2> "$build/fuzz/$t.log"
  status=$?
  after=$(ls "$crashes" | wc -l)
  grep -E "^stat::(number_of_executed_units|peak_rss_mb)|^#[0-9]+ +DONE" "$build/fuzz/$t.log" | tail -3
  if [ $status -ne 0 ] || [ "$after" -gt "$before" ]; then
    found=1
    summary="$summary\n  $t: FOUND something, see $crashes and $build/fuzz/$t.log"
    grep -m1 -E "ERROR: (AddressSanitizer|libFuzzer|UndefinedBehaviorSanitizer)|runtime error|fuzz property" "$build/fuzz/$t.log"
  else
    summary="$summary\n  $t: ok"
  fi
done

printf "\nSummary:$summary\n"
exit $found
