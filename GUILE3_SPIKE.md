# Guile 3 spike (December 2026)

Goal: see how hard it is to run TeXmacs on a current Guile (3.0.12 from
Homebrew) instead of the embedded Guile 1.8 (`tm-guile188`).

## How to build and run

```bash
brew install guile
cmake -S . -B build-guile3 -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=/opt/homebrew/opt/qt -DSCHEME_IMPL=guile3
cmake --build build-guile3 -j16
TEXMACS_PATH=$PWD/build-guile3/TeXmacs \
  build-guile3/TeXmacs.app/Contents/MacOS/TeXmacs -x '(display 1)' -q
```

Any `SCHEME_IMPL` other than `embedded18` uses the system Guile through
pkg-config and the `GUILE_D` code path. `TM_GUILE_LOAD_TRACE=1` prints every
Scheme file as it is loaded. Use a fresh `XDG_CACHE_HOME` when changing
`progs`, or Guile reuses stale compiled files from `~/.cache/guile`.

## Where it stands

- The C++ side builds and links against Guile 3 with small changes in
  `src/Scheme/Guile/guile_tm.{hpp,cpp}`.
- TeXmacs boots, evaluates Scheme, and loads `kernel/boot/*`,
  `kernel/library/*`, `kernel/regexp/*` and `kernel/logic/*` (about 20 files).
- It stops in `kernel/texmacs/tm-preferences.scm`: `tm-define` expands to code
  that embeds procedure objects, which Guile 3's compiler cannot write to a
  `.go` file ("unhandled constant"). Everything after that fails, so there is
  no usable editor yet.
- With `GUILE_AUTO_COMPILE=0` (interpreted) it fails earlier, in
  `kernel/regexp/regexp-select.scm`, for a different reason.

## Incompatibilities found, and what was done

| Guile 1.8 feature | Guile 3 | Change |
| --- | --- | --- |
| `scm_internal_lazy_catch` | removed; lazy mode aborts | pre-unwind handler via `scm_c_with_throw_handler` |
| `scm_long2num`, `scm_num2long`, `scm_sizet` | removed | `scm_from_long`, `scm_to_long`, `size_t` |
| strings are bytes | strings are Unicode | convert as Latin-1 to keep bytes 1:1 |
| `(debug-enable 'debug)`, `(debug-set! stack N)` | options gone | skipped on `guile-d` |
| definitions inside `(if ...)` | not allowed | made top level (dropped Guile 1.4/1.6 branches) |
| startup code runs in `(guile)`, seen by all modules | runs in `(guile-user)` | switch to `(guile)` from C before booting |
| `%module-public-interface` | `module-public-interface` | branch on `guile-d?` |
| `syntax-error` as a TeXmacs function | core special form | renamed to `tm-syntax-error` |
| `lazy-catch` | removed | alias to `with-throw-handler` |
| `re-export` of names that clash with core (`when`, `exec-file`) | error | `inherit-modules` attaches interfaces instead |
| transitive module imports through `(guile)` | not transitive | `texmacs-module` imports every inherited interface |
| macros expanded lazily at first use | expanded eagerly, files compiled | interfaces attached at compile time (`eval-when`) |
| curried `(define ((f ...) ...) ...)` | needs `(ice-9 curried-definitions)` | imported in every TeXmacs module |

All Scheme changes keep the Guile 1.8 build working (checked).

## The hard part

The remaining problems come from TeXmacs relying on Guile 1.8's lazy,
interpreter-only evaluation:

1. `tm-define` and friends splice live procedure objects into macro output.
   These need to become references to named bindings so the code compiles.
2. Load order and macro visibility: Guile 3 needs a macro to be visible when a
   file is compiled, not when its code first runs.
3. Text encoding: TeXmacs strings are byte strings. Latin-1 keeps them intact,
   but any Scheme code that treats them as characters needs checking.

## Startup time (rough)

| Build | Cold | Warm |
| --- | --- | --- |
| Guile 1.8, full boot | 2.75 s | 1.35 s |
| Guile 3, about 20 kernel files only, compiled | 4.1 s | 0.9 s |

The Guile 3 numbers are not comparable yet, since it loads only a fraction of
the 465 Scheme files. Compiling costs about 3 s on a cold cache.
