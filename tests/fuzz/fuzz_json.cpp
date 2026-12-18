/******************************************************************************
* MODULE     : fuzz_json.cpp
* DESCRIPTION: Fuzz the JSON reader and printer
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
  if (size > FUZZ_MAX_INPUT || size < 1) return -1;
  int mode= data[0] & 1;
  string s= fuzz_string (data + 1, size - 1);
  FUZZ_GUARD ({
    tree t= json_to_tree (s, mode);
    (void) tree_to_json (t, mode);
  });
  return 0;
}
