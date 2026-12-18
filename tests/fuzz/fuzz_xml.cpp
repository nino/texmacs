/******************************************************************************
* MODULE     : fuzz_xml.cpp
* DESCRIPTION: Fuzz the XML and HTML parsers (HTML/MathML import and paste)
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
  uint8_t mode= data[0];
  string s= fuzz_string (data + 1, size - 1);
  FUZZ_GUARD ({
    switch (mode % 3) {
    case 0: (void) parse_xml (s); break;
    case 1: (void) parse_plain_html (s); break;
    case 2: (void) clean_html (parse_html (s)); break;
    }
  });
  return 0;
}
