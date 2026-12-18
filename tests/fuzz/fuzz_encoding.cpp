/******************************************************************************
* MODULE     : fuzz_encoding.cpp
* DESCRIPTION: Fuzz the character set converters and verbatim import
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#include "fuzz_common.hpp"
#include "convert.hpp"
#include "converter.hpp"

extern "C" int
LLVMFuzzerInitialize (int*, char***) {
  fuzz_init ();
  return 0;
}

extern "C" int
LLVMFuzzerTestOneInput (const uint8_t* data, size_t size) {
  if (size > FUZZ_MAX_INPUT || size < 1) return -1;
  uint8_t mode= data[0];
  string s= fuzz_string (data + 1, size - 1);
  FUZZ_GUARD ({
    switch (mode % 6) {
    case 0: (void) cork_to_utf8 (utf8_to_cork (s)); break;
    case 1: (void) utf8_to_cork (cork_to_utf8 (s)); break;
    case 2: (void) strict_cork_to_utf8 (s); break;
    case 3: (void) utf8_to_html (s); break;
    case 4: (void) verbatim_document_to_tree (s, (mode & 8) != 0, "utf-8"); break;
    case 5: (void) verbatim_document_to_tree (s, (mode & 8) != 0, "iso-8859-1"); break;
    }
  });
  return 0;
}
