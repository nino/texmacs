/******************************************************************************
* MODULE     : fuzz_scheme.cpp
* DESCRIPTION: Fuzz the reader of Scheme trees (.stm files, preferences,
*              data passed between C++ and Scheme)
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#include "fuzz_common.hpp"
#include "convert.hpp"

extern "C" int
LLVMFuzzerInitialize (int*, char***) {
  fuzz_init ();
  return 0;
}

extern "C" int
LLVMFuzzerTestOneInput (const uint8_t* data, size_t size) {
  if (size > FUZZ_MAX_INPUT) return -1;
  string s= fuzz_string (data, size);
  FUZZ_GUARD ({
    scheme_tree t= string_to_scheme_tree (s);
    (void) scheme_tree_to_string (t);
    (void) block_to_scheme_tree (s);
    (void) scheme_document_to_tree (s);
  });
  return 0;
}
