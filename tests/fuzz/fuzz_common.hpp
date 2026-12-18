/******************************************************************************
* MODULE     : fuzz_common.hpp
* DESCRIPTION: Shared set-up for the libFuzzer targets
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#ifndef FUZZ_COMMON_H
#define FUZZ_COMMON_H

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include "string.hpp"
#include "tree.hpp"

// Inputs larger than this mostly slow the fuzzer down without reaching
// new code; libFuzzer's -max_len usually keeps them far smaller anyway.
#define FUZZ_MAX_INPUT (64 * 1024)

// The converters look up tables (encodings, entities, ...) under
// $TEXMACS_PATH. Point it at the source tree unless the caller already did.
static inline void
fuzz_init () {
  setenv ("TEXMACS_PATH", TEXMACS_FUZZ_DATA_DIR, 0);
}

static inline string
fuzz_string (const uint8_t* data, size_t size) {
  return string ((const char*) data, (int) size);
}

// TeXmacs reports malformed input by throwing a string (see tm_throw), which
// the application catches and shows as an error. That is not a bug, so the
// targets swallow it; crashes, sanitizer reports, hangs and leaks are.
#define FUZZ_GUARD(...)                         \
  try { __VA_ARGS__; }                          \
  catch (string&) {}

#endif // FUZZ_COMMON_H
