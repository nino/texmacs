# Guile 3 spike (December 2026)

Goal: see how hard it is to run TeXmacs on a current Guile (3.0.12 from
Homebrew) instead of the embedded Guile 1.8 (`tm-guile188`).

## How to build and run

```bash
brew install guile
cmake -S . -B build-guile3 -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=/opt/homebrew/opt/qt -DSCHEME_IMPL=guile3
cmake --build build-guile3 -j16
GUILE_AUTO_COMPILE=0 TEXMACS_PATH=$PWD/build-guile3/TeXmacs \
  build-guile3/TeXmacs.app/Contents/MacOS/TeXmacs
```

Any `SCHEME_IMPL` other than `embedded18` uses the system Guile through
pkg-config and the `GUILE_D` code path. Guile's own auto-compilation must
stay off (`GUILE_AUTO_COMPILE=0`): TeXmacs compiles its files itself (see
"Compiling" below).

Environment variables:

- `TEXMACS_GUILE_CACHE=0` turns the compiled-code cache off (everything is
  interpreted);
- `TEXMACS_GUILE_CACHE_TRACE=1` prints each file as it is compiled;
- `TEXMACS_GUILE_CACHE_OPT=n` sets the optimization level (default 1);
- `TM_GUILE_LOAD_TRACE=1` prints every Scheme file as it starts loading, and
  makes `kill -USR1 <pid>` print the last form read (file and line) and a
  Scheme backtrace, which helps with hangs.

## Where it stands

- TeXmacs builds against Guile 3, boots with no Scheme errors, and opens a
  working editor: typing text and math, toolbars, and the native menus work.
- Loading every TeXmacs module one by one: 460 of 462 load. The other two
  (`text/cyrillic/cp1251-kbd.scm`, `koi8-kbd.scm`) also fail on Guile 1.8:
  their modes are defined nowhere and nothing loads them.
- The Guile 1.8 build still works with all the Scheme changes (same check:
  460 of 462).
- Scheme code is compiled and cached on first use; startup then takes the
  same time as Guile 1.8 (see below). Loading every module from the cache
  gives the same 460 of 462, and LaTeX and HTML export give the same output
  as on 1.8.
- Strings still cross between C++ and Scheme as Latin-1 (see To do).

## Incompatibilities found, and what was done

| Guile 1.8 behavior | Guile 3 | Change |
| --- | --- | --- |
| `scm_internal_lazy_catch` | removed; lazy mode aborts | pre-unwind handler via `scm_c_with_throw_handler` |
| `scm_long2num`, `scm_num2long`, `scm_sizet` | removed | `scm_from_long`, `scm_to_long`, `size_t` |
| finalizers run on the main thread | run on a separate thread | disabled; run from `call_scheme`, since TeXmacs' allocator is not thread-safe (crashed in `tree::tree`) |
| strings are bytes | strings are Unicode | convert as Latin-1 to keep bytes 1:1 |
| source files read as bytes | read as UTF-8 | Latin-1 reader installed from `%load-hook` for every load |
| `(debug-enable 'debug)`, `(debug-set! stack N)` | options gone | skipped on `guile-d` |
| definitions inside `(if ...)` | local to the `if` | made top level, or `module-define!` |
| startup code runs in `(guile)`, seen by all modules | runs in `(guile-user)` | switch to `(guile)` from C before booting |
| `%module-public-interface` | `module-public-interface` | branch on `guile-d?` |
| `load-module` | removed | `primitive-load` |
| `syntax-error` as a TeXmacs function | core special form | renamed to `tm-syntax-error` |
| `...` as a function (inclusive range) | reserved syntax keyword | renamed to `..=` (9 uses) |
| `lazy-catch` | removed | alias to `with-throw-handler` |
| `re-export` of names that clash with core (`when`, `exec-file`) | error | `inherit-modules` attaches interfaces instead |
| names resolved late through the root module | imports are not transitive | every TeXmacs module uses the root module itself, which imports every inherited module |
| `tm-define` switching the current module around a `define` | leaves unbound placeholders | `eval` the definition in the root module |
| `procedure-source` of closures | always `#f` | menu actions record their source (`thunk/source`) for balloons, shortcuts and check marks |
| curried `(define ((f ...) ...) ...)` | needs `(ice-9 curried-definitions)` | imported in every TeXmacs module |
| macros expanded when code first runs | expanded when a file loads | see below |

### Eager macro expansion

Guile 1.8 expanded a macro only when the code using it first ran. Guile 3
expands a whole form when it is loaded. That exposed:

- load-order dependencies: `tm-modes` and `tm-plugins` use macros from
  `tm-dialogue`, which loaded after them (moved earlier in `init-texmacs.scm`);
- a macro that expands to itself (`concat-isolate!` in `math/math-edit.scm`),
  which made loading hang (now a function);
- six latent bugs in code that was never run, each now fixed: a `when` with no
  body (wallet), an `item` with one widget and a misplaced parenthesis (gpg),
  an `if` with three branches (client), an unquoted `()` (tmtex-ieee) and an
  intentionally broken debug menu that now fails when shown, not when loaded.

## Compiling

Guile's own compiler (`GUILE_AUTO_COMPILE=1`) cannot compile TeXmacs: it
expands a whole file before running any of it, but TeXmacs creates macros at
run time (`tm-define-macro`, `tm-menu`, ...) and uses them further down the
same file, and many macros read tables that earlier forms fill in.

`kernel/boot/guile-cache.scm` (loaded first by `init-texmacs.scm`) replaces
`primitive-load` and `primitive-load-path` for TeXmacs' own files:

- **First load:** each form is expanded in Guile's compile-and-eval mode, which
  runs every part as soon as it is expanded, exactly like the interpreter,
  and also returns all of it (macro definitions included). When the file has
  loaded, the expanded forms are compiled together and written to
  `~/.cache/guile/ccache/3.0-*/texmacs/<path>.go`.
- **Later loads:** the compiled file runs instead, with no expansion and no
  interpretation.
- **Invalidation:** a cached file is used only if it is newer than its
  source and than every `.scm` file of TeXmacs, since a change to any macro
  can change how other files expand. Changing one file recompiles what loads
  (about 4 s for a full startup).
- **Macros that do work while expanding** (filling tables, checking for external
  tools: `converter`, `lazy-define`, `lazy-format`, `define-group`, ...) call
  `(expansion-not-cacheable!)`. The top-level form that used them is cached
  as source and expanded again at every load, as before.
- **Cached files are read into memory**, not mapped: mapped constants are
  read-only, and some TeXmacs code modifies quoted lists (crashed with
  SIGBUS).
- **Optimization level 1:** compiling everything takes 4 s instead of 106 s at
  the default level 2, with no difference in startup time.

Changes made for this:

- `tm-define` decides at run time whether a function is new or overloaded:
  that was decided at expansion time, which a cache would freeze.
- `on-exit` chains the previous exit handler at run time: it embedded the
  handler procedure in its expansion, which cannot be compiled.
- Modules are not declarative (`user-modules-declarative?` is off), so
  their definitions can be redefined from other modules.

## To do

- [ ] Make TeXmacs strings proper UTF-8 when they cross into Scheme. The
  spike converts them as Latin-1 and reads `.scm` files as Latin-1, so bytes
  survive unchanged, which means Guile sees each byte of a multi-byte
  character as a separate character (wrong `string-length`, `string-ref`,
  regexps, case folding). TeXmacs' internal encoding (Cork / its own byte
  encoding) needs mapping to Unicode at the C++/Scheme boundary, and Scheme
  code that relies on byte-level string handling needs checking. Strings with
  characters above 255 currently go to C++ as UTF-8 with a warning.
- [x] Compile the Scheme code.
- [ ] Recompile only what changed: today any change to a TeXmacs `.scm`
  file invalidates the whole cache.
- [ ] Exercise more of the editor: plugins, file formats, LaTeX export.
- [ ] Clean up: the `when` from `abbrevs` overrides Guile's core `when` in every
  module, which prints a warning per module.

## Startup time

Full startup to the `-x` command and quit, warm font cache, Apple Silicon:

| Build | Time |
| --- | --- |
| Guile 1.8 | 1.25 s |
| Guile 3, interpreted (`TEXMACS_GUILE_CACHE=0`) | 2.4 s |
| Guile 3, compiled (cached) | 1.25 s |
| Guile 3, first start (compiles everything) | 4 s |

The rest of startup is no longer Scheme: loading every TeXmacs module from
the cache takes 2 s, against 11 s while compiling them.
