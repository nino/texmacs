# Fuzz tests

Coverage-guided fuzz tests for the parts of TeXmacs that read files and
pasted text: the `.tm` reader, Scheme trees, XML/HTML, JSON and the
character set converters. Each `fuzz_*.cpp` is a
[libFuzzer](https://llvm.org/docs/LibFuzzer.html) target, built with
AddressSanitizer and UndefinedBehaviorSanitizer.

| Target     | Code under test |
|------------|-----------------|
| `texmacs`  | `texmacs_document_to_tree` (incl. upgrades from versions after 1.0.7.9), `tree_to_texmacs` |
| `scheme`   | `string_to_scheme_tree`, `block_to_scheme_tree`, `scheme_document_to_tree` |
| `xml`      | `parse_xml`, `parse_plain_html`, `parse_html` + `clean_html` |
| `json`     | `json_to_tree`, `tree_to_json` |
| `encoding` | UTF-8 ⇄ Cork, `utf8_to_html`, verbatim import |

Targets whose input starts with a "mode" byte use it to choose the entry
point; the rest of the input is the text.

The targets do not start Scheme, so they leave out code that calls it: the
LaTeX and BibTeX parsers (which look up LaTeX commands in Scheme tables) and
the upgrade of documents from version 1.0.7.9 and older (which parses
formulas with the math grammars). For those documents `fuzz_texmacs` runs
only the reader.

A string exception from `tm_throw` (`FAILED`, `ASSERT`) counts as a clean
rejection, because the application catches it. Crashes, sanitizer reports,
hangs (10 s per input) and memory blow-ups count as bugs.

## Build

Needs clang (Apple's clang lacks libFuzzer; on macOS use Homebrew's `llvm`).

```sh
CC=clang CXX=clang++ cmake -S . -B build-fuzz -G Ninja \
  -DTEXMACS_FUZZ=ON -DSCHEME_IMPL=guile3
ninja -C build-fuzz fuzz
```

`TEXMACS_FUZZ` instruments all of TeXmacs, so use a build directory of its
own. The binaries end up in `build-fuzz/fuzz/`.

## Run

```sh
tests/fuzz/run.sh              # every target for 60 s each
tests/fuzz/run.sh -t 600 xml   # one target for 10 minutes
```

The first run seeds each corpus from `seeds/` and from files in the source
tree; later runs continue from `build-fuzz/fuzz/corpus/`. Anything found is
saved in `build-fuzz/fuzz/crashes/<target>/`, with the log in
`build-fuzz/fuzz/<target>.log`. To reproduce one:

```sh
build-fuzz/fuzz/fuzz_xml build-fuzz/fuzz/crashes/xml/crash-…
```

## Regression inputs

After fixing a bug, copy the input that found it to `regressions/<target>/`
with a name that says what it was. `ctest` in the build directory replays
`seeds/` and `regressions/` through every target once:

```sh
ctest --test-dir build-fuzz -R fuzz_
```
