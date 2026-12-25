
/******************************************************************************
* MODULE     : new_window.cpp
* DESCRIPTION: Global window management
* COPYRIGHT  : (C) 1999-2012  Joris van der Hoeven
*******************************************************************************
* This software falls under the GNU general public license version 3 or later.
* It comes WITHOUT ANY WARRANTY WHATSOEVER. For details, see the file LICENSE
* in the root directory or <http://www.gnu.org/licenses/gpl-3.0.html>.
******************************************************************************/

#include "tm_data.hpp"
#include "convert.hpp"
#include "file.hpp"
#include "web_files.hpp"
#include "tm_link.hpp"
#include "message.hpp"
#include "dictionary.hpp"
#include "new_document.hpp"

/******************************************************************************
* Geometry of windows, so that it can be restored in a later session
******************************************************************************/

string
window_get_geometry_state (url win) {
  tm_window w= concrete_window (win);
  if (w == NULL) return "";
  return get_window_geometry_state (w->win);
}

void
window_set_geometry_state (url win, string state) {
  tm_window w= concrete_window (win);
  if (w == NULL) return;
  set_window_geometry_state (w->win, state);
}

/******************************************************************************
* Manage global list of windows
******************************************************************************/

static int last_window= 1;
static array<url> all_windows;
extern int nr_windows;

/*
static path
reset (path p, int i) {
  if (is_nil (p)) return p;
  else if (p->item == i) return p->next;
  else return path (p->item, reset (p->next, i));
}
*/

url
create_window_id () {
  url r= "tmfs://window/" * as_string (last_window);
  all_windows << r;
  last_window++;
  return r;
}

void
destroy_window_id (url win) {
  for (int i=0; i<N(all_windows); i++)
    if (all_windows[i] == win) {
      all_windows= append (range (all_windows, 0, i),
                           range (all_windows, i+1, N(all_windows)));
      return;
    }
}

url
abstract_window (tm_window win) {
  if (win == NULL) return url_none ();
  return win->id;
}

/******************************************************************************
* Low level creation and destruction of windows
******************************************************************************/

static hashmap<url,tm_window> tm_window_table (NULL);

class kill_window_command_rep: public command_rep {
  url* id;
public:
  inline kill_window_command_rep (url* id2): id (id2) {}
  inline ~kill_window_command_rep () { tm_delete (id); }
  inline void apply () {
    object cmd= list_object (symbol_object ("safely-kill-window"),
                             object (*id));
    exec_delayed (scheme_cmd (cmd)); }
  tm_ostream& print (tm_ostream& out) {
    return out << "<command kill_window>"; }
};

url
new_window (bool map_flag= true, tree geom= "") {
  int mask= 0;
  if (get_preference ("header") == "on") mask += 1;
  if (get_preference ("main icon bar") == "on") mask += 2;
  if (get_preference ("mode dependent icons") == "on") mask += 4;
  if (get_preference ("focus dependent icons") == "on") mask += 8;
  if (get_preference ("user provided icons") == "on") mask += 16;
  if (get_preference ("status bar") == "on") mask += 32;
  //if (get_preference ("side tools") == "on") mask += 64;
  //if (get_preference ("left tools") == "on") mask += 128;
  if (get_preference ("bottom tools") == "on") mask += 256;
  if (get_preference ("extra tools") == "on") mask += 512;
  url* id= tm_new<url> (url_none ());
  command quit= tm_new<kill_window_command_rep> (id);
  tm_window win= tm_new<tm_window_rep> (texmacs_widget (mask, quit), geom);
  tm_window_table (win->id)= win;
  if (map_flag) win->map ();
  *id= abstract_window (win);
  return abstract_window (win);
}

static bool
delete_view_from_window (url win) {
  array<url> vs= get_all_views ();
  for (int i=0; i<N(vs); i++)
    if (view_to_window (vs[i]) == win) {
      detach_view (vs[i]);
      // delete_view (vs[i]);
      // Don't delete view alltogether, because at least one view is needed
      // for making the 'buffer_modified' predicate function appropriately
      return true;
    }
  return false;
}

void
delete_window (url win_u) {
  tm_window win= concrete_window (win_u);
  if (win == NULL) return;
  while (delete_view_from_window (win_u)) {}
  win->unmap ();
  tm_window_table->reset (win->id);
  destroy_window_widget (win->win);
  tm_delete (win);
}

tm_window
concrete_window (url win) {
  return tm_window_table [win];
}

/******************************************************************************
* Manage global list of windows
******************************************************************************/

array<url>
windows_list () {
  return all_windows;
}

int
get_nr_windows () {
  return nr_windows;
}

bool
has_current_window () {
  tm_view vw= concrete_view (get_current_view_safe ());
  return vw != NULL && vw->win != NULL;
}

tm_window
concrete_window () {
  tm_view vw= concrete_view (get_current_view_safe ());
  ASSERT (vw->win != NULL, "no window attached to view");
  return vw->win;
}

url
get_current_window () {
  if (!has_current_window ()) return url ("");
  tm_window win= concrete_window ();
  return abstract_window (win);
}

array<url>
buffer_to_windows (url name) {
  array<url> r, vs= buffer_to_views (name);
  for (int i=0; i<N(vs); i++) {
    url win= view_to_window (vs[i]);
    if (!is_none (win)) r << win;
  }
  return r;
}

url
window_to_buffer (url win) {
  return view_to_buffer (window_to_view (win));
}

url
window_to_view (url win) {
  array<url> vs= get_all_views ();
  for (int i=0; i<N(vs); i++)
    if (view_to_window (vs[i]) == win)
      return vs[i];
  return url_none ();
}

void
window_set_buffer (url win, url name) {
  url old= window_to_view (win);
  if (is_none (old) || view_to_buffer (old) == name) return;
  window_set_view (win, get_passive_view (name), false);
}

void
window_focus (url win) {
  if (win == get_current_window ()) return;
  url old= window_to_view (win);
  if (is_none (old)) return;
  set_current_view (old);
}

void
window_raise (url win) {
  // Make win the current window and bring it (or its tab) to the front
  tm_window w= concrete_window (win);
  if (w == NULL) return;
  w->map ();
  window_focus (win);
  if (get_current_window () == win)
    send_keyboard_focus (get_current_editor ());
}

void
switch_to_window (url new_w) {
  url old_w= get_current_window ();
  if (new_w == old_w) return;
  url old_u= window_to_view (old_w);
  url new_u= window_to_view (new_w);
  if (!is_none (old_u) && !is_none (new_u)) {
    tm_view old_vw = concrete_view (old_u);
    if (old_vw != NULL) {
      //old_vw->ed->end_editing ();
      old_vw->ed->suspend ();
    }
  }
  if (!is_none (new_u)) {
    tm_view new_vw = concrete_view (new_u);
    //attach_view (new_w, new_u);
    //set_current_view (new_u);
    tm_window win= concrete_window (new_w);
    if (win != NULL) win->map ();
    if (new_vw != NULL) {
      //new_vw->ed->start_editing ();
      new_vw->ed->resume ();
      send_keyboard_focus (new_vw->ed);
    }
  }
}

/******************************************************************************
* Other subroutines
******************************************************************************/

void
create_buffer (url name, tree doc) {
  if (!is_nil (concrete_buffer (name))) return;
  set_buffer_tree (name, doc);
}

void
new_buffer_in_this_window (url name, tree doc) {
  if (is_nil (concrete_buffer (name)))
    create_buffer (name, doc);
  switch_to_buffer (name);
}

#ifdef QTTEXMACS
void gui_hold_windows (bool flag);
void gui_show_windows_later ();
extern bool headless_mode;
#endif

// When TeXmacs starts, all windows stay hidden until the documents of the
// previous session have been opened.  Then only the window or tab in front is
// drawn, and gets its menus; the others get theirs when they are first used or
// when TeXmacs has nothing else to do (see edit_interface_rep::resume).
static bool building_first_window= false;
static bool restoring_windows= false;
static array<url> hidden_windows;
static time_t pending_until= 0;

bool
is_building_first_window () {
  return building_first_window;
}

bool
is_restoring_windows () {
  return restoring_windows;
}

bool
are_windows_pending () {
  // Background documents wait until their windows have been shown, or for a
  // moment if they are in tabs that cannot be seen
  return N(hidden_windows) != 0 || texmacs_time () < pending_until;
}

void
open_windows_of_previous_session () {
  call ("delay-shortcuts");
  restoring_windows= true;
  building_first_window= true;
  url win= open_window ();
  building_first_window= false;
  url scratch= window_to_view (win);
  eval ("(restore-session-at-startup)");
  if (window_to_view (win) == scratch && !is_none (scratch)) {
    // Nothing was opened in the first window
    url cur= get_current_view ();
    set_current_view (scratch);
    view_to_editor (scratch) -> resume ();
    set_current_view (cur);
  }
  startup_mark ("documents loaded");
  restoring_windows= false;
  url front= get_current_window ();
  if (concrete_window (front) != NULL)
    get_current_editor () -> build_menus ();
#if defined(QTTEXMACS) && defined(OS_MACOS)
  if (!headless_mode && !support_functionality ("tab")) {
    // Show the front window first, and the others behind it a moment later
    array<url> others;
    for (int i=0; i<N(hidden_windows); i++)
      if (hidden_windows[i] != front) others << hidden_windows[i];
    hidden_windows= others;
    if (concrete_window (front) != NULL) window_raise (front);
    if (N(others) != 0) gui_show_windows_later ();
    return;
  }
#endif
#ifdef QTTEXMACS
  gui_hold_windows (true);
#endif
  for (int i=0; i<N(hidden_windows); i++) {
    tm_window w= concrete_window (hidden_windows[i]);
    if (w != NULL) w->map ();
  }
#ifdef QTTEXMACS
  gui_hold_windows (false);
#endif
  hidden_windows= array<url> ();
  if (support_functionality ("tab")) pending_until= texmacs_time () + 1500;
  if (concrete_window (front) != NULL) window_raise (front);
}

bool
show_hidden_window () {
  // Show one more window of the previous session; return false after the last
  while (N(hidden_windows) != 0) {
    tm_window w= concrete_window (hidden_windows[0]);
    hidden_windows= range (hidden_windows, 1, N(hidden_windows));
    if (w == NULL) continue;
#ifdef QTTEXMACS
    gui_hold_windows (true);
    w->map ();
    gui_hold_windows (false);
#endif
    if (N(hidden_windows) == 0) startup_mark ("all windows shown");
    return N(hidden_windows) != 0;
  }
  return false;
}

url
new_buffer_in_new_window (url name, tree doc, tree geom) {
  if (is_nil (concrete_buffer (name)))
    create_buffer (name, doc);
  url win= new_window (false, geom);
  window_set_view (win, get_passive_view (name), true);
  tm_window w= concrete_window (win);
  if (restoring_windows) hidden_windows << win;
  else if (w != NULL) w->map ();
  return win;
}

/******************************************************************************
* Exported routines
******************************************************************************/

url
create_buffer () {
  url name= make_new_buffer ();
  switch_to_buffer (name);
  return name;
}

url
open_window (tree geom) {
  url name= make_new_buffer ();
  return new_buffer_in_new_window (name, tree (DOCUMENT), geom);
}

void
clone_window () {
  url win= new_window (false);
  window_set_view (win, get_passive_view (get_current_buffer ()), true);
  tm_window w= concrete_window (win);
  if (w != NULL) w->map ();
}

void
kill_buffer (url name) {
  array<url> vs= buffer_to_views (name);
  for (int i=0; i<N(vs); i++)
    if (!is_none (vs[i])) {
      url prev= get_recent_view (name, false, true, false, true);
      if (is_none (prev)) {
        prev= get_recent_view (name, false, true, false, false);
        if (is_none (prev)) continue;
        prev= get_new_view (view_to_buffer (prev));
      }
      window_set_view (view_to_window (vs[i]), prev, false);
    }
  remove_buffer (name);
}

void
kill_window (url wname) {
  array<url> vs= get_all_views ();
  for (int i=0; i<N(vs); i++) {
    url win= view_to_window (vs[i]);
    if (!is_none (win) && win != wname) {
      set_current_view (vs[i]);
      // FIXME: make sure that win obtains the focus of the GUI too
      delete_window (wname);
      return;
    }
  }
  if (number_of_servers () == 0) get_server () -> quit ();
  else delete_window (wname);
}

void
kill_current_window_and_buffer () {
  if (N(bufs) <= 1) get_server () -> quit();
  url name= get_current_buffer ();
  array<url> vs= buffer_to_views (get_current_buffer ());
  url win= get_current_window ();
  bool kill= true;
  for (int i=0; i<N(vs); i++)
    if (view_to_window (vs[i]) != win)
      kill= false;
  kill_window (win);
  if (kill) remove_buffer (name);
}
