# Tab search and the profile switcher

## Search tabs (Ctrl+Shift+A)

Also **Search tabs** in the main menu. A panel over the page with a search box
and every open tab, most recently used first. Type to narrow the list, **↑ / ↓**
(or Page Up / Down) to move, **Enter** to open the highlighted tab, **Esc** to
close. The **×** on a row closes that tab (Ctrl+Shift+T brings it back, as for
any closed tab). A sleeping tab is woken when you pick it.

How a query matches (`lib/utils/tab_search.dart`, pure logic):

* the query is split into words; **every** word must be found, in any order, in
  the title, the site name, the address or the group name, ignoring case;
* a word that starts the title ranks first, then one that starts a title word,
  then the site name, then the middle of a title, then the group, then the rest
  of the address. Ties go to the more recently used tab, then strip order;
* pasted addresses work: a leading `https://`, `www.` and a trailing `/` are
  ignored on both sides;
* nothing typed is stored or sent anywhere; it lives in the panel only.

UI: `lib/ui/tabs/tab_search_dialog.dart` (`showTabSearch`, `TabSearchPanel`).
Rows have a fixed height that grows with the Windows text-size setting, so the
highlighted row can be scrolled into view exactly. Wiring is `_showTabSearch`
in `lib/main.dart`; a second Ctrl+Shift+A while it is open is ignored.

Tests: `test/tab_search_test.dart` (ranking, matching, odd input, 5,000 tabs)
and `test/tab_search_dialog_test.dart` (keyboard, mouse, closing from the list,
40 tabs scrolling, dialog behaviour, narrow window, every theme, large text).

## Switch profile (Ctrl+Shift+M)

Also **Switch profile…** in the account menu. A profile is its own window with
its own cookies, logins and engine data; opening one starts a new window and
leaves this one alone. Not offered in private windows.

* **Default** is always listed first, then the others by name. This window's
  profile is marked **This window** and is not clickable.
* The field at the bottom makes a new profile (up to 24 characters; the name
  must not already exist) and opens its window.
* If the new window cannot start, the profile is not kept, and the message
  stays in the panel.
* One action at a time: a double click cannot open two windows.

Where the list comes from (`lib/services/profile_registry.dart`): the names live
in the encrypted cloud store, but that store is **per profile**, so a window can
only read the names its own profile saved. The old menu therefore showed no other
profiles from inside a named profile, and Default was never listed. Now the list
is the union of:

1. saved `profile` records (name and id),
2. the folders in `%LOCALAPPDATA%\Cinder\Profiles` (also what a guest has, since
   a guest saves nothing), and
3. Default, plus this window's own profile.

A profile found only by its folder is shown with a name made from its id
(`side-project` -> "Side Project"). Folder names are only trusted if they match
`[a-z0-9_-]{1,32}`; links and files are ignored; at most 50 are read.

A new profile's folder name is made from its name (`Work stuff` -> `work-stuff`),
with a short random suffix when that is taken, is `default`, or the name has no
usable letters. It can never contain `.`, `/` or `\`.

UI: `lib/ui/profiles/profile_switcher.dart`. Tests: `test/profile_registry_test.dart`
(names, ids, merging, reading the folder) and `test/profile_switcher_test.dart`
(opening, creating, failures, double clicks, closing, dialog, layout, colours).

### Limits

* Removing or renaming a profile is not offered. Removing one would also have to
  deal with its saved-password vault and key, which needs its own design.
* Clicking a profile that already has a window open starts a second window on
  the same folder; Cinder cannot bring the existing one forward.
* Run from another profile, a profile's saved name is not readable (see above);
  it appears as its capitalised folder name.
