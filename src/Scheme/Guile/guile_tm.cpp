
/******************************************************************************
* MODULE     : guile_tm.cpp
* DESCRIPTION: Interface to Guile
* COPYRIGHT  : (C) 1999-2011  Joris van der Hoeven and Massimiliano Gubinelli
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#ifdef OS_MINGW
  //FIXME: if this include is not here we have compilation problems on mingw32
  //       (probably name clashes with Windows headers)
  //#include "tree.hpp"
#endif
#include <string>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef GUILE_D
#include <fcntl.h>
#ifndef OS_MINGW
#include <sys/mman.h>
#include <sys/stat.h>
#endif
#endif
  //#include "Glue/glue.hpp"

#include "guile_tm.hpp"
#include "blackbox.hpp"
#include "file.hpp"
#include "../Scheme/glue.hpp"
#include "convert.hpp" // tree_to_texmacs (should not belong here)

/******************************************************************************
 * Installation of guile and initialization of guile
 ******************************************************************************/
bool scm_busy= false;

#if (defined(GUILE_C) || defined(GUILE_D))
static void (*old_call_back) (int, char**)= NULL;

#ifdef GUILE_D
// Guile reads these variables while it boots.  They are put back afterwards,
// so that a Guile started from TeXmacs (a session, say) does not get them.
static const char* guile_vars[]= {
  "GUILE_AUTO_COMPILE", "GUILE_SYSTEM_PATH", "GUILE_SYSTEM_COMPILED_PATH" };
static const int nr_guile_vars= 3;
static char* saved_guile_vars[nr_guile_vars];

static void
set_guile_vars () {
  for (int i=0; i<nr_guile_vars; i++) {
    char* val= getenv (guile_vars[i]);
    saved_guile_vars[i]= val == NULL? NULL: strdup (val);
  }
  // TeXmacs compiles its files itself (see guile-cache.scm)
  setenv ("GUILE_AUTO_COMPILE", "0", 1);
  // A packaged TeXmacs has Guile's own Scheme files next to its own
  char* tmpath= getenv ("TEXMACS_PATH");
  if (tmpath == NULL) return;
  std::string dir= std::string (tmpath) + "/../guile";
  if (access ((dir + "/scheme/ice-9/boot-9.scm").c_str (), R_OK) != 0) return;
  setenv ("GUILE_SYSTEM_PATH", (dir + "/scheme").c_str (), 1);
  setenv ("GUILE_SYSTEM_COMPILED_PATH", (dir + "/compiled").c_str (), 1);
}

static void
restore_guile_vars () {
  for (int i=0; i<nr_guile_vars; i++)
    if (saved_guile_vars[i] == NULL) unsetenv (guile_vars[i]);
    else {
      setenv (guile_vars[i], saved_guile_vars[i], 1);
      free (saved_guile_vars[i]);
    }
}
#endif

static void
new_call_back (void *closure, int argc, char** argv) {
  (void) closure;
#ifdef GUILE_D
  restore_guile_vars ();
  // Guile 2+ runs finalizers on a separate thread by default.  Smob free
  // functions call tm_delete, and TeXmacs' allocator is not thread-safe,
  // so run finalizers on the main thread instead (see TeXmacs_call_scm).
  scm_set_automatic_finalization_enabled (0);
  // Nearly everything that is made during startup stays in use, so looking for
  // garbage then is a waste of time (see scheme_startup_finished)
  scm_gc_disable ();
#endif
  old_call_back (argc, argv);
}
#endif


#ifdef GUILE_D
// TeXmacs strings cross into Scheme as Latin-1 (one char per byte); see
// guile_tm.hpp.  Scheme code only makes characters above 255 by accident
// (integer->char, Unicode case tables); such a string cannot go back byte for
// byte: report it, and encode it as UTF-8 instead of throwing.
char*
tm_scm_to_latin1_stringn (SCM s, size_t* len) {
  size_t n= scm_c_string_length (s);
  // Not scm_to_latin1_stringn: it stops at the first zero byte.
  char* r= (char*) scm_malloc (n + 1);
  for (size_t i= 0; i < n; i++) {
    scm_t_wchar c= SCM_CHAR (scm_c_string_ref (s, i));
    if (c > 255) {
      free (r);
      static int reported= 0;
      if (reported++ < 5) {
        SCM port= scm_current_error_port ();
        scm_puts ("TeXmacs] wide string passed to C++: ", port);
        scm_write (s, port);
        scm_newline (port);
      }
      return scm_to_utf8_stringn (s, len);
    }
    r[i]= (char) c;
  }
  r[n]= '\0';
  *len= n;
  return r;
}
#endif

int guile_argc;
char **guile_argv;

void
scheme_startup_finished () {
#ifdef GUILE_D
  static bool done= false;
  if (!done) scm_gc_enable ();
  done= true;
#endif
}

void
start_scheme (int argc, char** argv, void (*call_back) (int, char**)) {
  guile_argc = argc;
  guile_argv = argv;
#if (defined(GUILE_C) || defined(GUILE_D))
  old_call_back= call_back;
#ifdef GUILE_D
  set_guile_vars ();
#endif
  scm_boot_guile (argc, argv, new_call_back, 0);
#else
#ifdef DOTS_OK
  gh_enter (argc, argv, (void (*)(...)) ((void*) call_back));
#else
  gh_enter (argc, argv, call_back);
#endif
#endif
}



/******************************************************************************
 * Catching errors (with thanks to Dale P. Smith)
 ******************************************************************************/

SCM
TeXmacs_lazy_catcher (void *data, SCM tag, SCM throw_args) {
  SCM eport= scm_current_error_port();
  scm_handle_by_message_noexit (data, tag, throw_args);
  scm_force_output (eport);
  scm_ithrow (tag, throw_args, 1);
  return SCM_UNSPECIFIED; /* never returns */
}

#ifdef GUILE_D
/* Guile 2+ removed lazy catch; a pre-unwind throw handler sees the error
   before the stack unwinds. It only reports the error: once it returns,
   the throw continues to the enclosing scm_internal_catch. */
static SCM
TeXmacs_preunwind_handler (void *data, SCM tag, SCM throw_args) {
  SCM eport= scm_current_error_port();
  scm_handle_by_message_noexit (data, tag, throw_args);
  scm_force_output (eport);
  return SCM_UNSPECIFIED;
}

static SCM
scm_internal_lazy_catch (SCM tag, scm_t_catch_body body, void *body_data,
                         scm_t_catch_handler handler, void *handler_data) {
  (void) handler;
  return scm_c_with_throw_handler (tag, body, body_data,
                                   TeXmacs_preunwind_handler, handler_data, 0);
}
#endif

SCM
TeXmacs_catcher (void *data, SCM tag, SCM args) {
  (void) data;
  return scm_cons (tag, args);
}

/******************************************************************************
 * Evaluation of files
 ******************************************************************************/

#ifndef DEBUG_ON
static SCM
TeXmacs_lazy_eval_file (char *file) {
  return scm_internal_lazy_catch (SCM_BOOL_T,
                                  (scm_t_catch_body) scm_c_primitive_load, file,
                                  (scm_t_catch_handler) TeXmacs_lazy_catcher, file);
}
#endif

static SCM
TeXmacs_eval_file (char *file) {
#ifndef DEBUG_ON
  return scm_internal_catch (SCM_BOOL_T,
                             (scm_t_catch_body) TeXmacs_lazy_eval_file, file,
                             (scm_t_catch_handler) TeXmacs_catcher, file);
#else
  return 	scm_c_primitive_load (file);										 
#endif
}

SCM
eval_scheme_file (string file) {
    //static int cumul= 0;
    //timer tm;
  if (DEBUG_STD) debug_std << "Evaluating " << file << "...\n";
  c_string _file (file);
  SCM result= TeXmacs_eval_file (_file);
    //int extra= tm->watch (); cumul += extra;
    //cout << extra << "\t" << cumul << "\t" << file << "\n";
  return result;
}

/******************************************************************************
 * Evaluation of strings
 ******************************************************************************/

#ifndef DEBUG_ON
static SCM
TeXmacs_lazy_eval_string (char *s) {
  return scm_internal_lazy_catch (SCM_BOOL_T,
                                  (scm_t_catch_body) scm_c_eval_string, s,
                                  (scm_t_catch_handler) TeXmacs_lazy_catcher, s);
}
#endif

static SCM
TeXmacs_eval_string (char *s) {
#ifndef DEBUG_ON
  return scm_internal_catch (SCM_BOOL_T,
                             (scm_t_catch_body) TeXmacs_lazy_eval_string, s,
                             (scm_t_catch_handler) TeXmacs_catcher, s);
#else
  return  scm_c_eval_string(s);
#endif
}

SCM
eval_scheme (string s) {
    // cout << "Eval] " << s << "\n";
#ifdef DEBUG_ON
if ( ! scm_busy) {
#endif
  c_string _s (s);
  SCM result= TeXmacs_eval_string (_s);
  return result;
#ifdef DEBUG_ON
  } else return SCM_BOOL_F;
#endif
}

/******************************************************************************
 * Using scheme objects as functions
 ******************************************************************************/

struct arg_list { int  n; SCM* a; };

static SCM
TeXmacs_call (arg_list* args) {
  switch (args->n) {
    case 0: return scm_call_0 (args->a[0]); break;
    case 1: return scm_call_1 (args->a[0], args->a[1]); break;
    case 2: return scm_call_2 (args->a[0], args->a[1], args->a[2]); break;
    case 3:
      return scm_call_3 (args->a[0], args->a[1], args->a[2], args->a[3]); break;
    default:
    {
      int i;
      SCM l= SCM_NULL;
      for (i=args->n; i>=1; i--)
        l= scm_cons (args->a[i], l);
      return scm_apply_0 (args->a[0], l);
    }
  }
}

#ifndef DEBUG_ON
static SCM
TeXmacs_lazy_call_scm (arg_list* args) {
  return scm_internal_lazy_catch (SCM_BOOL_T,
                                  (scm_t_catch_body) TeXmacs_call, (void*) args,
                                  (scm_t_catch_handler) TeXmacs_lazy_catcher, (void*) args);
}
#endif

static SCM
TeXmacs_call_scm (arg_list *args) {
#ifdef GUILE_D
  scm_run_finalizers ();
#endif
#ifndef DEBUG_ON
  return scm_internal_catch (SCM_BOOL_T,
                             (scm_t_catch_body) TeXmacs_lazy_call_scm, (void*) args,
                             (scm_t_catch_handler) TeXmacs_catcher, (void*) args);
#else
  return TeXmacs_call(args);
#endif
}

SCM
call_scheme (SCM fun) {
// uncomment block to display scheme call
/*
  SCM ENDLscm= scm_from_locale_string ("\n");
  SCM source=scm_procedure_source(fun);
  scm_call_2(scm_c_eval_string("display*"), source, ENDLscm);
  scm_call_2(scm_c_eval_string("display*"),  scm_procedure_environment(fun), ENDLscm);
  scm_call_2(scm_c_eval_string("display*"),  scm_procedure_properties(fun), ENDLscm);
  //DBGFMT1(debug_tmwidgets, source);
*/
  SCM a[]= { fun }; arg_list args= { 0, a };
  return TeXmacs_call_scm (&args);
}

SCM
call_scheme (SCM fun, SCM a1) {
  SCM a[]= { fun, a1 }; arg_list args= { 1, a };
  return TeXmacs_call_scm (&args);
}

SCM
call_scheme (SCM fun, SCM a1, SCM a2) {
  SCM a[]= { fun, a1, a2 }; arg_list args= { 2, a };
  return TeXmacs_call_scm (&args);
}

SCM
call_scheme (SCM fun, SCM a1, SCM a2, SCM a3) {
  SCM a[]= { fun, a1, a2, a3 }; arg_list args= { 3, a };
  return TeXmacs_call_scm (&args);
}

SCM
call_scheme (SCM fun, SCM a1, SCM a2, SCM a3, SCM a4) {
  SCM a[]= { fun, a1, a2, a3, a4 }; arg_list args= { 4, a };
  return TeXmacs_call_scm (&args);
}

SCM
call_scheme (SCM fun, array<SCM> a) {
  const int n= N(a);
  STACK_NEW_ARRAY(scm, SCM, n+1);
  int i;
  scm[0]= fun;
  for (i=0; i<n; i++) scm[i+1]= a[i];
  arg_list args= { n, scm };
  SCM ret= TeXmacs_call_scm (&args);
  STACK_DELETE_ARRAY(scm);
  return ret;
}


/******************************************************************************
 * Miscellaneous routines for use by glue only
 ******************************************************************************/

string
scheme_dialect () {
#ifdef GUILE_A
  return "guile-a";
#else
#ifdef GUILE_B
  return "guile-b";
#else
#ifdef GUILE_C
  return "guile-c";
#else
#ifdef GUILE_D
  return "guile-d";
#else
  return "unknown";
#endif
#endif
#endif
#endif
}

#if (defined(GUILE_C) || defined(GUILE_D))
#define SET_SMOB(smob,data,type)   \
SCM_NEWSMOB (smob, SCM_UNPACK (type), data);
#else
#define SET_SMOB(smob,data,type)   \
SCM_NEWCELL (smob);              \
SCM_SETCAR (smob, (SCM) (type)); \
SCM_SETCDR (smob, (SCM) (data));
#endif


/******************************************************************************
 * Booleans
 ******************************************************************************/


SCM
bool_to_scm (bool flag) {
  return scm_bool2scm (flag);
}

#if (defined(GUILE_A) || defined(GUILE_B))
int
scm_to_bool (SCM flag) {
  return scm_scm2bool (flag);
}
#endif

/******************************************************************************
 * Integers
 ******************************************************************************/

SCM
int_to_scm (int i) {
  return scm_long2scm ((long) i);
}

SCM
long_to_scm (long l) {
  return scm_long2scm (l);
}

#if (defined(GUILE_A) || defined(GUILE_B))
int
scm_to_int (SCM i) {
  return (int) scm_scm2long (i);
}

long
scm_to_long (SCM l) {
  return scm_scm2long (l);
}
#endif

/******************************************************************************
 * Floating point numbers
 ******************************************************************************/
#if 0
bool scm_is_double (scm o) {
  return SCM_REALP(o);
}
#endif

SCM
double_to_scm (double i) {
  return scm_double2scm (i);
}

#if (defined(GUILE_A) || defined(GUILE_B))
double
scm_to_double (SCM i) {
  return scm_scm2double (i);
}
#endif

/******************************************************************************
 * Strings
 ******************************************************************************/


tmscm
string_to_tmscm (string s) {
  c_string _s (s);
#ifdef DEBUG_ON
  if (! scm_busy) {
#endif
  SCM r= scm_str2scm (_s, N(s));
  return r;
#ifdef DEBUG_ON
  } else return SCM_BOOL_F;
#endif
}

string
tmscm_to_string (tmscm s) {
  guile_str_size_t len_r;
  char* _r= scm_scm2str (s, &len_r);
  string r (_r, len_r);
#ifdef OS_WIN32
  scm_must_free(_r);
#else
  free (_r);
#endif
  return r;
}

/******************************************************************************
 * Symbols
 ******************************************************************************/

#if 0
bool tmscm_is_symbol (tmscm s) {
  return SCM_NFALSEP (scm_symbol_p (s));
}
#endif

tmscm
symbol_to_tmscm (string s) {
  c_string _s (s);
  SCM r= scm_symbol2scm (_s);
  return r;
}

string
tmscm_to_symbol (tmscm s) {
  guile_str_size_t len_r;
  char* _r= scm_scm2symbol (s, &len_r);
  string r (_r, len_r);
#ifdef OS_WIN32
  scm_must_free(_r);
#else
  free (_r);
#endif
  return r;
}

/******************************************************************************
 * Blackbox
 ******************************************************************************/

#if defined(SIZEOF_ENT) && SIZEOF_ENT == SCM_SIZEOF_LONG_LONG
static long long blackbox_tag;
#define SCM_BLACKBOXP(t) (SCM_NIMP (t) && (((long long) SCM_CAR (t)) == blackbox_tag))
#else
static long blackbox_tag;
#define SCM_BLACKBOXP(t) (SCM_NIMP (t) && (((long) SCM_CAR (t)) == blackbox_tag))
#endif

bool
tmscm_is_blackbox (tmscm t) {
  return SCM_BLACKBOXP (t);
}

tmscm
blackbox_to_tmscm (blackbox b) {
  SCM blackbox_smob;
  SET_SMOB (blackbox_smob, (void*) (tm_new<blackbox> (b)), (SCM) blackbox_tag);
  return blackbox_smob;
}

blackbox
tmscm_to_blackbox (tmscm blackbox_smob) {
  return *((blackbox*) SCM_CDR (blackbox_smob));
}

static SCM
mark_blackbox (SCM blackbox_smob) {
  (void) blackbox_smob;
  return SCM_BOOL_F;
}

static scm_sizet
free_blackbox (SCM blackbox_smob) {
  blackbox *ptr = (blackbox *) SCM_CDR (blackbox_smob);
#ifdef DEBUG_ON
  scm_busy= true;
#endif
  tm_delete (ptr);
#ifdef DEBUG_ON
  scm_busy= false;
#endif
  return 0;
}

int
print_blackbox (SCM blackbox_smob, SCM port, scm_print_state *pstate) {
  (void) pstate;
  string s = "<blackbox>";
  int type_ = type_box (tmscm_to_blackbox(blackbox_smob)) ;
  if (type_ == type_helper<tree>::id) {
    tree t= tmscm_to_tree (blackbox_smob);
    s= "<tree " * tree_to_texmacs (t) * ">";
  }
  else if (type_ == type_helper<observer>::id) {
    s= "<observer>";
  }
  else if (type_ == type_helper<widget>::id) {
    s= "<widget>";
  }
  else if (type_ == type_helper<promise<widget> >::id) {
    s= "<promise-widget>";
  }
  else if (type_ == type_helper<command>::id) {
    command cmd= tmscm_to_command (blackbox_smob);
    s= print_to_string<command> (cmd);
  }
  else if (type_ == type_helper<url>::id) {
    url u= tmscm_to_url (blackbox_smob);
    s= "<url " * as_string (u) * ">";
  }
  else if (type_ == type_helper<modification>::id) {
    s= "<modification>";
  }
  else if (type_ == type_helper<patch>::id) {
    s= "<patch>";
  }
  
  scm_display (string_to_tmscm (s), port);
  return 1;
}

static SCM
cmp_blackbox (SCM t1, SCM t2) {
  return scm_bool2scm (tmscm_to_blackbox (t1) == tmscm_to_blackbox (t2));
}



/******************************************************************************
 * Initialization
 ******************************************************************************/


#ifdef SCM_NEWSMOB
void
initialize_smobs () {
  blackbox_tag= scm_make_smob_type (const_cast<char*> ("blackbox"), 0);
  scm_set_smob_mark (blackbox_tag, mark_blackbox);
  scm_set_smob_free (blackbox_tag, free_blackbox);
  scm_set_smob_print (blackbox_tag, print_blackbox);
  scm_set_smob_equalp (blackbox_tag, cmp_blackbox);
}

#else

scm_smobfuns blackbox_smob_funcs = {
  mark_blackbox, free_blackbox, print_blackbox, cmp_blackbox
};


void
initialize_smobs () {
  blackbox_tag= scm_newsmob (&blackbox_smob_funcs);
}

#endif

tmscm object_stack;

#if defined(GUILE_D) && !defined(OS_MINGW)
static SCM
load_compiled_file (SCM name) {
  // As (load-thunk-from-memory (get-bytevector-all port)), but without first
  // copying the file through a port: that took half of the time.  Guile makes
  // its own copy, so the file only has to stay mapped until then.
  char* s= scm_to_locale_string (name);
  int fd= open (s, O_RDONLY);
  free (s);
  struct stat st;
  if (fd < 0) return SCM_BOOL_F;
  if (fstat (fd, &st) != 0 || st.st_size == 0) { close (fd); return SCM_BOOL_F; }
  void* p= mmap (NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
  close (fd);
  if (p == MAP_FAILED) return SCM_BOOL_F;
  SCM bv= scm_pointer_to_bytevector (scm_from_pointer (p, NULL),
                                     scm_from_size_t (st.st_size),
                                     SCM_UNDEFINED, SCM_UNDEFINED);
  static SCM load_thunk=
    scm_permanent_object (scm_c_private_ref ("system vm loader",
                                             "load-thunk-from-memory"));
  SCM r= scm_call_1 (load_thunk, bv);
  munmap (p, st.st_size);
  return r;
}
#endif

void
initialize_scheme () {
  const char* init_prg =
  "(read-set! keywords 'prefix)\n"
  "(read-enable 'positions)\n"
#ifndef GUILE_D
  "(debug-enable 'debug)\n"
#endif
#ifdef DEBUG_ON
  "(debug-enable 'backtrace)\n"
#endif
  "\n"
  "(define (display-to-string obj)\n"
  "  (call-with-output-string\n"
  "    (lambda (port) (display obj port))))\n"
  "(define (object->string obj)\n"
  "  (call-with-output-string\n"
  "    (lambda (port) (write obj port))))\n"
  "\n"
  "(define (texmacs-version) \"" TEXMACS_VERSION "\")\n"
  "(define object-stack '(()))";
  
#ifdef GUILE_D
  // As in Guile 1.8, evaluate TeXmacs' own definitions in the root module,
  // which every module imports, so that e.g. texmacs-module is visible when
  // a module file is autoloaded.  (eval-string restores the current module,
  // so this has to be done from C.)
  scm_set_current_module (scm_c_resolve_module ("guile"));
  // Scheme strings hold TeXmacs' byte strings one byte per character (see
  // guile_tm.hpp), but Guile converts strings with the locale's charset
  // wherever it talks to the system: file names, directory entries, the
  // environment, shell commands, regular expressions.  With a UTF-8 locale
  // a non-ASCII file name came out encoded twice.  A Latin-1 character
  // locale makes those conversions byte for byte too, as in Guile 1.8.
  // TeXmacs' own C++ code does not depend on LC_CTYPE.
  // (Guile's setlocale, not C's: Guile updates its own state with it.)
  scm_c_eval_string (
    "(let loop ((l '(\"en_US.ISO8859-1\" \"en_US.ISO-8859-1\""
    "                \"C.ISO-8859-1\" \"en_US.iso88591\")))"
    "  (cond ((null? l)"
    "         (display \"TeXmacs] no Latin-1 locale: non-ASCII file names \""
    "                  (current-error-port))"
    "         (display \"may fail\\n\" (current-error-port)))"
    "        ((not (false-if-exception (setlocale LC_CTYPE (car l))))"
    "         (loop (cdr l)))))"
    "(for-each (lambda (p) (set-port-encoding! p \"ISO-8859-1\"))"
    "  (list (current-input-port) (current-output-port)"
    "        (current-error-port)))");
  // Read Scheme files byte for byte, as Guile 1.8 did: TeXmacs strings are
  // byte strings and cross into Scheme as Latin-1 (see guile_tm.hpp).
  // primitive-load decodes as UTF-8 unless the file has a coding: cookie, but
  // it reads through current-reader if that is set.  Module autoloading
  // resets current-reader, so %load-hook, which runs just before each file
  // is opened, sets it again.
  scm_c_eval_string ("(fluid-set! %default-port-encoding \"ISO-8859-1\")");
  scm_c_eval_string (
    "(define tm-last-read #f)"
    "(define (tm-latin1-reader port)"
    // only file ports: string ports keep their text as UTF-8 internally
    "  (if (and (file-port? port)"
    "           (not (equal? (port-encoding port) \"ISO-8859-1\")))"
    "      (set-port-encoding! port \"ISO-8859-1\"))"
    "  (set! tm-last-read (cons (port-filename port) (port-line port)))"
    "  (read port))"
    "(fluid-set! current-reader tm-latin1-reader)");
  if (getenv ("TM_GUILE_LOAD_TRACE") == NULL)
    scm_c_eval_string (
      "(set! %load-hook (lambda (f)"
      "  (fluid-set! current-reader tm-latin1-reader)))");
  else {
    // Print each file as it loads, and a backtrace on kill -USR1 <pid>
    scm_c_eval_string (
      "(set! %load-hook (lambda (f)"
      "  (fluid-set! current-reader tm-latin1-reader)"
      "  (display \"[load] \" (current-error-port))"
      "  (display f (current-error-port))"
      "  (newline (current-error-port))))"
      "(sigaction SIGUSR1 (lambda (sig)"
      "  (display \"[usr1] last read: \" (current-error-port))"
      "  (write tm-last-read (current-error-port))"
      "  (newline (current-error-port))"
      "  (display-backtrace (make-stack #t) (current-error-port))"
      "  (force-output (current-error-port))))");
  }
#endif
  scm_c_eval_string (init_prg);
#if defined(GUILE_D) && !defined(OS_MINGW)
  scm_c_define_gsubr ("tm-load-compiled-file", 1, 0, 0,
                      (scm_t_subr) load_compiled_file);
#endif
  initialize_smobs ();
  initialize_glue ();
  object_stack= scm_lookup_string ("object-stack");
  
    // uncomment to have a guile repl available at startup	
    //	gh_repl(guile_argc, guile_argv);
    //scm_shell (guile_argc, guile_argv);
  
  
}

