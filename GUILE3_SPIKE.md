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
  build-guile3/TeXmacs.app/Contents/MacOS/TeXmacs
```

Any `SCHEME_IMPL` other than `embedded18` uses the system Guile through
pkg-config and the `GUILE_D` code path. TeXmacs turns Guile's own
auto-compilation off when it starts Guile, as it compiles its files itself (see
"Compiling" below).

To make an app that runs without Homebrew:

```bash
packages/macos/make-app.sh build-guile3 build-guile3/distr/TeXmacs.app
```

It contains Qt, libguile and the libraries they need, and Guile's own Scheme files
with their compiled versions in `share/guile`, next to `share/TeXmacs`. If
TeXmacs finds them there, it points Guile to them while Guile boots
(`GUILE_SYSTEM_PATH`, `GUILE_SYSTEM_COMPILED_PATH`), and then puts the environment
back, so that a Guile session still uses your own Guile. The app is signed for
this Mac only, and needs about the same macOS version as Homebrew's libraries.

Environment variables:

- `TEXMACS_GUILE_CACHE=0` turns the compiled-code cache off (everything is
  interpreted);
- `TEXMACS_GUILE_CACHE_TRACE=1` prints each file as it is compiled;
- `TEXMACS_GUILE_CACHE_OPT=n` sets the optimization level (default 1);
- `TM_GUILE_LOAD_TRACE=1` prints every Scheme file as it starts loading, and
  makes `kill -USR1 <pid>` print the last form read (file and line) and a
  Scheme backtrace, which helps with hangs.

## Tests

`tests/guile3/run.sh` runs a script from that folder inside TeXmacs, on one
build or on both:

```bash
tests/guile3/run.sh 3 modules          # on build-guile3/
tests/guile3/run.sh 1.8 modules        # on build/
tests/guile3/run.sh compare encoding   # on both, and shows the differences
```

- `modules`: loads every TeXmacs module (expected: 460 load, 2 fail);
- `encoding`: non-ASCII text, export, file names and shell commands;
- `editing`: edits a document, expands the menus, exports to LaTeX and HTML;
- `bytes`: what Guile's character functions do with bytes 128-255.
- `keys`: the Mac OS word and line deletion keys (run with `LOOK=macos`);
- `gpg`: keys, encryption, the wallet and their dialogues;
- `plugins`: loads every plugin, with its configuration and input conversion;
- `sessions`: live Scheme, Python and shell sessions;
- `shortcuts`: shortcut lookup, and the shortcuts shown in the menus;
- `printing`: PDF and PostScript export, printing, preview, slides.

No window opens (`SHOW=1` opens one), and each run uses its own empty settings,
cache and GnuPG folder, so yours are not touched. Stand-ins for `security`,
`lp`, `lpr` and `open` keep the tests away from your keychain and printers. `BUILD18` and `BUILD3` select
other build folders, or a folder with a packaged app. `NO_HOMEBREW=1` keeps the
Guile 3 run from reading anything of Homebrew; the other options are at the top of the script.
Expected differences: `object` in `encoding`, which only comes from how `write`
escapes characters, and three lines in `bytes` (see "Strings"). All the other
tests give the same results on both versions.

## Where it stands

- TeXmacs builds against Guile 3, boots with no Scheme errors, and opens a
  working editor: typing text and math, toolbars, and the native menus work.
- Loading every TeXmacs module one by one: 460 of 462 load. The other two
  (`text/cyrillic/cp1251-kbd.scm`, `koi8-kbd.scm`) also fail on Guile 1.8:
  their modes are defined nowhere and nothing loads them.
- The Guile 1.8 build still works with all the Scheme changes (same check:
  460 of 462).
- Scheme code is compiled and cached on first use; startup is then
  slightly faster than Guile 1.8 (see below). Loading every module from the cache
  gives the same 460 of 462, and LaTeX and HTML export give the same output
  as on 1.8.
- Non-ASCII text, file names, menus and shell commands behave as on 1.8 (see
  "Strings" below).

## Incompatibilities found, and what was done

| Guile 1.8 behavior | Guile 3 | Change |
| --- | --- | --- |
| `scm_internal_lazy_catch` | removed; lazy mode aborts | pre-unwind handler via `scm_c_with_throw_handler` |
| `scm_long2num`, `scm_num2long`, `scm_sizet` | removed | `scm_from_long`, `scm_to_long`, `size_t` |
| finalizers run on the main thread | run on a separate thread | disabled; run from `call_scheme`, since TeXmacs' allocator is not thread-safe (crashed in `tree::tree`) |
| strings are bytes | strings are Unicode | convert as Latin-1 to keep bytes 1:1 (see "Strings") |
| system calls take strings as bytes | encoded with the locale (UTF-8), so non-ASCII file names came out encoded twice | Latin-1 `LC_CTYPE` and standard ports |
| case conversion leaves bytes 128-255 alone | changes them as Latin-1 letters, which breaks UTF-8 text | ASCII-only versions in `boot.scm` |
| `read-line`, `pretty-print` in the core | in `(ice-9 rdelim)`, `(ice-9 pretty-print)` | added to the root module |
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
| `scm_to_latin1_stringn` copies all bytes | stops at the first zero byte | copied by hand in `guile_tm.cpp` |
| `lazy-keyboard`, `lazy-format`, `lazy-input-converter` inside a false `when` do nothing | registered anyway, as the macro is expanded with the `when` | they register at run time |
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
- **Invalidation:** a cached file is used only if it is newer than its source, and
  if no `.scm` file of TeXmacs (and not Guile itself) has changed since, as a
  change to any macro can change how other files expand. A `signature` file in the
  cache records their number, sizes and times. Times alone were not enough: a newly
  installed app can be older than the cache of the previous one. Changing one
  file recompiles what loads (about 4 s for a full startup).
- **Shipped compiled:** `packages/macos/make-app.sh` runs
  `packages/macos/compile-scheme.scm`, so the installed app contains the compiled
  files and its first launch compiles nothing. A macro redefined in a user's own
  files does not change app files that are already compiled.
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

## Strings

TeXmacs strings are byte strings, and which encoding the bytes are in depends
on where they come from:

- document text is in TeXmacs' own encoding: Cork (T1) bytes, with everything
  else written as `<#4E2D>` or `<alpha>`;
- file names, translations and other interface text are UTF-8;
- Scheme code converts between the two itself (`utf8->cork`, `cork->utf8`),
  and positions in strings (cursor paths, `substring`) count bytes.

Nothing in a C++ `string` says which kind it is, so decoding strings as UTF-8 on
the way into Scheme would be wrong for document text: a Cork `é` is a lone
byte (0xE9), and some Cork byte pairs are also valid UTF-8 characters. Positions
would no longer match C++ either. Real Unicode strings would need TeXmacs
itself to move off Cork, in C++ and in the document format code.

So Scheme strings hold one character per byte (Latin-1), as in Guile 1.8, and
Guile's own conversions are made byte for byte as well: Latin-1 `LC_CTYPE`,
ports and source files. Only file ports are switched to Latin-1, since string
ports keep their text as UTF-8 internally. Checked against 1.8 with the same
test on both builds: Cork conversion, LaTeX/HTML/verbatim export, regexps,
case conversion, non-ASCII file names (TeXmacs and Guile functions),
directory listings, environment, shell commands, and translations. In the
GUI: typing accented and Chinese text, saving and reopening a file with a
non-ASCII name, the Recent menu, and a French interface.

Known differences: case-insensitive regexps on non-ASCII bytes work (1.8
raised an error), and `write` shows more bytes as `\xNN` (1.8's reader accepts
them).

## To do

- [x] Strings: same behavior as Guile 1.8 for non-ASCII text.
- [ ] Unicode strings throughout TeXmacs, if wanted: a separate project, not
  part of moving to Guile 3 (see "Strings").
- [x] Compile the Scheme code.
- [ ] Recompile only what changed: today any change to a TeXmacs `.scm`
  file invalidates the whole cache.
- [x] Plugins, sessions, GnuPG, wallet, printing and PDF export.
- [x] Installable Mac app (`packages/macos/make-app.sh`).
- [ ] Longer editing sessions, the client/server mode, other file formats.
- [ ] Drop Guile 1.8: the `tm-guile188` submodule, the code only it needs, and
  the `SCHEME_IMPL` switch.
- [ ] Clean up: the `when` from `abbrevs` overrides Guile's core `when` in every
  module, which prints a warning per module.

## Startup time

Full startup to the `-x` command and quit, warm font cache, Apple Silicon:

| Build | Time |
| --- | --- |
| Guile 1.8 | 1.3 s |
| Guile 3, interpreted (`TEXMACS_GUILE_CACHE=0`) | 2.1 s |
| Guile 3, compiled (cached) | 1.0 s |
| Guile 3, first start (compiles everything) | 4 s |

The rest of startup is no longer Scheme: loading every TeXmacs module from
the cache takes 2 s, against 11 s while compiling them.

### From launch to the first window

Time from starting the packaged app until its window shows the document of the
previous session (M4 Max, median of 6 launches, alternating between the two):

| | Before | After |
| --- | --- | --- |
| Normal launch | 1.38 s | 0.55 s |
| First launch after an install (single launches) | 5.2 s | 1.2 to 2.2 s |

What made the difference:

- The app ships with its Scheme compiled (see "Compiling").
- `init-texmacs.scm` only loads the cache; the rest is in
  `init-texmacs-main.scm`, which is compiled like any other file.
- The first window stays hidden until it shows a document, so its menus are built
  once (`open_windows_of_previous_session`).
- The keyboard definitions, which load a large part of TeXmacs, wait until the
  window is there (`delay-shortcuts`). Until then, help balloons do not mention
  shortcuts. A function that is called earlier has to be in a `lazy-define`.
- Programs are looked up in `$PATH` directly instead of by running `which`.
- Qt lists the fonts in the background, and Guile collects no garbage during the
  first two seconds.

`TEXMACS_STARTUP_TRACE=1` prints how long each step takes (macOS only).

#### Several documents, with cold caches

Time until all documents of the previous session are back, for four documents
opened as Finder does it (medians):

| | Before | After: typing works | After: all windows shown |
| --- | --- | --- | --- |
| Caches deleted | 2.1 s | 0.74 s | 0.83 s |
| Same, and the app's files not in memory | 2.2 s | 0.87 s | 0.96 s |
| Caches present | 0.8 to 1.0 s | 0.67 s | 0.77 s |

"Before" is the version of the table above, until its windows were shown. Memory
was emptied file by file, so a start after a reboot may be slower.

- The app ships with the environments of the usual styles
  (`packages/macos/compute-styles.scm`), which take up to a second to compute.
  They are not used if the user has own styles, packages or plug-ins.
- The window in front is shown first, then the others behind it, one at a time
  (`show_hidden_window`). Those get their menus afterwards (`menus_pending`).
- Chinese, Japanese and Korean fonts are only looked for when a document needs
  them, and the size of a font file and its number of fonts are read only once.
- Qt starts to watch the theme files after three seconds: macOS sometimes needs
  150 ms before it watches a file.
- Compiled Scheme files are mapped into memory (`load_compiled_file`), after they
  have been read ahead in the background (`mac_prepare_files`).

`TEXMACS_STARTUP_TRACE=key` also types a letter as soon as a document has the
focus, to measure when the user can start typing.

What is left is spread out: macOS and Qt need about 0.15 s before TeXmacs can do
anything, and the rest is Guile, the menus, making and showing windows, reading
the styles, the list of fonts (only without caches) and typesetting.
