/******************************************************************************
* MODULE     : fuzz_texmacs.cpp
* DESCRIPTION: Fuzz the reader and writer of TeXmacs' own .tm format
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#include "fuzz_common.hpp"
#include "convert.hpp"
#include "path.hpp"

extern "C" int
LLVMFuzzerInitialize (int*, char***) {
  fuzz_init ();
  return 0;
}

// The format version a document declares, or "" for the pre-1.0 formats.
static string
declared_version (string s) {
  if (!starts (s, "<TeXmacs|")) return "";
  int i= search_forwards (">", 9, s);
  return s (9, i < 0? N(s): i);
}

extern "C" int
LLVMFuzzerTestOneInput (const uint8_t* data, size_t size) {
  if (size > FUZZ_MAX_INPUT) return -1;
  string s= fuzz_string (data, size);
  FUZZ_GUARD ({
    tree doc;
    string version= declared_version (s);
    // Upgrading documents from before version 1.0.7.10 parses formulas with
    // the math grammars, which live in Scheme, and these targets do not
    // start Scheme. Run only the reader on such documents.
    if (version == "") doc= string_to_tree (s, "0.0.0.0");
    else if (version_inf_eq (version, "1.0.7.9"))
      doc= texmacs_to_tree (s, version);
    // What File > Open does with a .tm file, including the upgrades from
    // older format versions.
    else doc= texmacs_document_to_tree (s);
    // Writing the result back and reading it again must not crash either.
    string out= tree_to_texmacs (doc);
    (void) texmacs_to_tree (out);
  });
  return 0;
}
