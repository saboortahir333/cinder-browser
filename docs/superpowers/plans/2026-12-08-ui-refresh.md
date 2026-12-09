# UI Refresh Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One shared menu look across the whole browser, richer home-page cards (with a Customize menu), and a small Chrome + Brave + Firefox nudge on the toolbar and main screens.

**Architecture:** A new `cinder_menu.dart` (built on the existing `PanelRow` panel look) replaces every Material `PopupMenuButton`/`showMenu`. New card widgets live in `lib/ui/start/cards/` behind one `HomeCard` frame and a `HomeCardPrefs` store (`PrefsStore` keys `home.card.<id>`). History, Bookmarks and Downloads share a new `ScreenFrame`/`ScreenHeader`. All Flutter/Dart; no new packages.

**Tech Stack:** Flutter 3.44 / Dart 3.12 (Windows), `flutter_test`, existing `BrowserPalette`, `PrefsStore`, `RequestFilter`, `DownloadService`, `BookmarkService`, `ClosedTabStack`.

**Spec:** `docs/superpowers/specs/2026-12-08-ui-refresh-design.md`

## Global Constraints

- No `BackdropFilter`, no `TextOverflow.fade`, no blurred shadows, no `drawShadow` on concave paths, no live-painted artwork (`docs/performance.md`). Glass = translucent gradient + hairline border, like `FrostedSurface`.
- Every menu is keyboard-usable (Up/Down/Home/End/Enter/Space/Esc), has a Semantics label per row, and its animation is off when `MediaQuery.disableAnimations` is true.
- Private windows keep today's home page (`PrivateHero` + search box): no cards.
- Card on/off choices are `PrefsStore` booleans named `home.card.<id>`, default on. Weather keeps its own `weather.enabled` (`WeatherService`).
- Menu actions keep their current behaviour; only the look and component change.
- Windows only. No new third-party packages.
- Every palette in `kPalettes` must pass the contrast tests, including the high-contrast ones.
- Commit steps below run only after the user has allowed commits (they have not been asked yet; ask at handoff). Do the work on a new branch `ui-refresh` cut from `main`; the private-window fix in `lib/main.dart`/`test/profile_paths_test.dart` and `run_release_on_d.ps1` are uncommitted on `main` and must not be lost or mixed into these commits.

## Review Focus

1. A menu opened at the right or bottom edge, or in a tiny window (320×240), must stay fully on screen and scroll (Task 1).
2. Opening a second menu while one is open must replace it, not stack two barriers (Task 1).
3. Very long titles, URLs and file names, and text scale 1.5, must ellipsize and never overflow a card (Tasks 5, 6).
4. A download with unknown size (`totalBytes == 0`) and a failed weather fetch must render without error (Tasks 5, 7).
5. Destructive red must be readable on dark themes, not only light ones (Tasks 1, 10).

---

## File Structure

| File | Responsibility |
|---|---|
| `lib/ui/chrome/panels.dart` (modify) | Public `PanelSurface`, `destructiveColor`, `PanelRow` gains `destructive`/`checked`/`glass` |
| `lib/ui/chrome/cinder_menu.dart` (new) | `showCinderMenu`, `CinderMenuButton`, entry types |
| `lib/ui/start/cards/home_card_prefs.dart` (new) | Which cards are on |
| `lib/ui/start/cards/home_card.dart` (new) | Card frame + ⋯ menu |
| `lib/ui/start/cards/{privacy,downloads,bookmarks,recently_closed}_card.dart` (new) | The four cards |
| `lib/ui/start/cards/home_cards_section.dart` (new) | Layout, empty-card hiding, `homeCustomizeEntries` |
| `lib/ui/chrome/shield_button.dart` (new) | Address-bar shield with count |
| `lib/ui/chrome/screen_widgets.dart` (new) | `ScreenFrame`, `ScreenHeader`, `ScreenListRow` |
| `lib/browser/session_model.dart` (modify) | `ClosedTabStack.take` |
| `lib/main.dart`, `lib/ui/start/weather_card.dart`, `lib/ui/start/start_widgets.dart`, `lib/ui/chrome/chrome_widgets.dart`, `lib/ui/passwords/password_manager_dialog.dart`, `lib/ui/downloads/downloads_window.dart` (modify) | Call sites |

---

### Task 1: Shared menu component

**Files:**
- Modify: `lib/ui/chrome/panels.dart` (make `_PanelSurface` public; extend `PanelRow`)
- Create: `lib/ui/chrome/cinder_menu.dart`
- Test: `test/cinder_menu_test.dart`

**Interfaces:**
- Produces (panels.dart): `class PanelSurface extends StatelessWidget { const PanelSurface({super.key, required BrowserPalette palette, required Widget child, bool glass = false}); }` (glass: fixed dark gradient `0xF2202028`→`0xF2181820`, white 14 % border, radius 14, no blur); `Color destructiveColor(BrowserPalette p)` (`0xFFB42318` on light palettes, `0xFFFF8A80` on dark); `PanelRow` gains `bool destructive = false`, `bool? checked` (check icon on the right when true), `bool glass = false` (light text, white hover tint).
- Produces (cinder_menu.dart): `enum CinderMenuStyle { panel, glass }`; `sealed class CinderMenuEntry<T>`; `class CinderMenuItem<T> extends CinderMenuEntry<T> { const CinderMenuItem({required T value, required String label, IconData? icon, String? shortcut, bool? checked, bool destructive = false, bool enabled = true}); }`; `class CinderMenuDivider<T> extends CinderMenuEntry<T> { const CinderMenuDivider(); }`; `Future<T?> showCinderMenu<T>(BuildContext context, {required List<CinderMenuEntry<T>> entries, BrowserPalette? palette, CinderMenuStyle style = CinderMenuStyle.panel, Rect? anchor, Offset? at, bool alignRight = false, double width = 240, String label = 'Menu'})` (exactly one of `anchor`/`at`; `palette` defaults to `kPalettes.first`); `Rect anchorRectOf(BuildContext context)`; `class CinderMenuButton<T> extends StatelessWidget { const CinderMenuButton({super.key, required Widget icon, required String tooltip, required List<CinderMenuEntry<T>> Function() entries, required void Function(T value) onSelected, BrowserPalette? palette, CinderMenuStyle style = CinderMenuStyle.panel, bool alignRight = true}); }`

- [ ] **Step 1: Write the failing tests** in `test/cinder_menu_test.dart`, using the `_app` wrapper pattern from `test/panels_test.dart`:
  - `opens under an anchor and returns the picked value`: tap Item B → future completes with `'b'`; item A/B labels were findable.
  - `opens at a point and stays inside the window`: at `Offset(990, 690)` in a 1000×700 window; `tester.getRect(find.byType(PanelSurface))` is within `Rect.fromLTWH(0,0,1000,700)`.
  - `stays on screen and scrolls in a 320×240 window` with 12 items: no exception, surface rect inside window, `find.byType(SingleChildScrollView)` found.
  - `Esc closes and returns null`.
  - `arrow keys move focus and Enter picks`: Down, Down, Enter on 3 items → third value.
  - `disabled item cannot be picked`; `checked item shows a check icon`; `destructive label uses destructiveColor(palette)` (read `Text.style.color`).
  - `a second menu replaces the first`: open twice; `find.byType(PanelSurface)` is `findsOneWidget`.
  - `no animation when animations are disabled`: with `disableAnimations: true`, the surface is present after a single `pump()`.
  - `destructiveColor has at least 4.5:1 contrast on panelColor for every palette` (use the luminance helper style from `test/palette_contrast_test.dart`).
- [ ] **Step 2: Run to verify failure**: `flutter test test/cinder_menu_test.dart` → FAIL (`cinder_menu.dart` missing).
- [ ] **Step 3: Implement** `PanelSurface`/`destructiveColor`/`PanelRow` changes in `panels.dart` (existing `showAnchoredPanel` and `MenuPanel` keep working: they use `PanelSurface(glass: false)`).
- [ ] **Step 4: Implement** `cinder_menu.dart`: build on `showGeneralDialog` like `showAnchoredPanel`; clamp horizontally; for `anchor` open below (flip above if there is no room); for `at` open at the point and flip to stay inside; keep a static reference to the open route and pop it before opening another; wrap rows in a `FocusTraversalGroup` with Up/Down/Home/End shortcuts and autofocus on the first enabled row.
- [ ] **Step 5: Run to verify pass**: `flutter test test/cinder_menu_test.dart test/panels_test.dart` → PASS.
- [ ] **Step 6: Commit** `feat(ui): shared Cinder menu on the panel look` (after user allows commits).

---

### Task 2: Replace the three button menus

**Files:**
- Modify: `lib/ui/start/weather_card.dart` (the `PopupMenuButton<_WeatherMenu>`, line ~137), `lib/main.dart` (`_buildAccountButton`, ~line 6107), `lib/ui/passwords/password_manager_dialog.dart` (`PopupMenuButton<String>`, ~line 253)
- Test: `test/weather_card_test.dart`

**Interfaces:**
- Consumes: `CinderMenuButton<T>`, `CinderMenuItem<T>`, `CinderMenuDivider<T>`, `CinderMenuStyle` (Task 1).

- [ ] **Step 1: Write the failing test** in `test/weather_card_test.dart`: `the weather menu opens in the glass style`: tap `Icons.more_horiz_rounded`, `pumpAndSettle`; `find.byType(PanelSurface)` found and its glass flag is true; the existing tests (`the menu switches to °F and back`, city dialog) must still pass unchanged.
- [ ] **Step 2: Run to verify failure**: `flutter test test/weather_card_test.dart` → the new test FAILS.
- [ ] **Step 3: Implement** the weather menu with `CinderMenuButton<_WeatherMenu>` (`style: glass`, `alignRight: true`; icons and labels exactly as today: "Change city…", "Show in °C/°F", "Refresh", "Hide weather").
- [ ] **Step 4: Implement** the account button with `CinderMenuButton<String>` (panel style, same four values `account`/`search`/`private`/`profiles`, shortcut hints move to the `shortcut` field, Divider before "Switch profile…", tooltip and badge logic unchanged). Implement the password manager "more" menu the same way (values `import`/`export`/`generate`/`settings`, divider before settings).
- [ ] **Step 5: Run** `flutter test test/weather_card_test.dart test/passwords/password_ui_test.dart` → PASS.
- [ ] **Step 6: Commit** `feat(ui): weather, account and password menus use the shared menu`.

---

### Task 3: Replace right-click menus and Material menu theme

**Files:**
- Modify: `lib/main.dart` (`_showBrowserContextMenu`, ~line 4703; `popupMenuTheme`, ~line 408), `lib/ui/site_permissions_ui.dart` (only if it still builds a Material menu)
- Test: `test/no_material_menus_test.dart` (new)

**Interfaces:**
- Consumes: `showCinderMenu<T>(…, at:)`, `CinderMenuItem`, `CinderMenuDivider`, `destructiveColor`.
- Keeps: `Future<_BrowserContextAction?> _showBrowserContextMenu({required Offset globalPosition, required List<List<_BrowserContextAction>> groups})` (same signature; four callers unchanged).

- [ ] **Step 1: Write the failing test** `test/no_material_menus_test.dart`: `lib/ contains no PopupMenuButton, PopupMenuItem or showMenu(` — walk `lib/**/*.dart`, skip `lib/src/`, `expect` the offender list is empty (print offenders in the reason).
- [ ] **Step 2: Run** `flutter test test/no_material_menus_test.dart` → FAIL listing `lib/main.dart` (and any other file).
- [ ] **Step 3: Implement** `_showBrowserContextMenu` with `showCinderMenu<_BrowserContextAction>(at: globalPosition, palette: _palette, entries: …)`: one `CinderMenuItem` per action (`_contextActionIcon`, `_contextActionLabel`, `destructive: _isDestructiveContextAction`), a `CinderMenuDivider` between groups; no tinted icon chips. Set `popupMenuTheme` to `color: panelColor(_palette)`, radius 14 with a `_palette.divider` border, so any Material menu left in a dialog matches. The theme stays as a safety net; the grep test only forbids the widgets.
- [ ] **Step 4: Run** `flutter test test/no_material_menus_test.dart` → PASS; `flutter analyze lib/main.dart` shows no new errors or warnings.
- [ ] **Step 5: Commit** `feat(ui): right-click menus use the shared menu`.

---

### Task 4: Card frame and card preferences

**Files:**
- Create: `lib/ui/start/cards/home_card_prefs.dart`, `lib/ui/start/cards/home_card.dart`
- Test: `test/home_cards_test.dart` (new)

**Interfaces:**
- Produces: `enum HomeCardId { topSites, privacy, downloads, bookmarks, recentlyClosed, recentPages }`; `abstract class HomeCardStore { Future<bool?> getBool(String key); Future<void> setBool(String key, bool value); }` (default implementation backed by `PrefsStore.instance`); `class HomeCardPrefs extends ChangeNotifier { HomeCardPrefs({HomeCardStore? store}); Future<void> load(); bool isOn(HomeCardId id); Future<void> setOn(HomeCardId id, bool on); }` storing `home.card.<id.name>`.
- Produces: `class HomeCardAction { const HomeCardAction({required String label, required IconData icon, required VoidCallback onSelected, bool destructive = false}); }`; `class HomeCard extends StatelessWidget { const HomeCard({super.key, required String title, required Widget child, List<HomeCardAction> actions = const [], VoidCallback? onHide, double? width, VoidCallback? onTap, String? semanticLabel}); }` — `FrostedSurface` radius 20, header with title and a ⋯ `CinderMenuButton` in glass style (actions, then divider, then "Hide this card" when `onHide != null`), hover raises tint only.

- [ ] **Step 1: Write failing tests** in `test/home_cards_test.dart` (memory `HomeCardStore` fake): `every card defaults to on`; `setOn persists under home.card.privacy and notifies`; `load restores a saved off value`; `HomeCard shows its title and a menu with Hide this card that calls onHide`; `HomeCard with no onHide has no hide item`.
- [ ] **Step 2: Run** `flutter test test/home_cards_test.dart` → FAIL.
- [ ] **Step 3: Implement** both files (signatures above).
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(home): card frame and card preferences`.

---

### Task 5: Privacy and Downloads cards

**Files:**
- Create: `lib/ui/start/cards/privacy_card.dart`, `lib/ui/start/cards/downloads_card.dart`
- Test: `test/home_cards_test.dart` (extend)

**Interfaces:**
- Consumes: `HomeCard`, `HomeCardAction` (Task 4); `DownloadItem`, `DownloadStatus` (`lib/models/download_item.dart`).
- Produces: `class PrivacyCard extends StatelessWidget { const PrivacyCard({super.key, required ValueListenable<int> blocked, required bool protectionOn, required VoidCallback onOpen, VoidCallback? onHide}); }` — big count and the line "trackers and ads blocked this session"; when `protectionOn` is false shows "Protection is off"; Semantics label `"<n> trackers and ads blocked this session"`.
- Produces: `class DownloadsCard extends StatelessWidget { const DownloadsCard({super.key, required List<DownloadItem> items, required void Function(DownloadItem) onReveal, required VoidCallback onOpenAll, VoidCallback? onHide}); }` — newest 3 by `startedAt`, name + status, a progress bar for `downloading`/`paused` items (indeterminate look at 0 when `totalBytes == 0`), footer "All downloads".

- [ ] **Step 1: Write failing tests**: `privacy card shows the count and updates when the notifier changes` (0 → 12); `privacy card says Protection is off when off`; `privacy card semantics label` (`bySemanticsLabel('12 trackers and ads blocked this session')`); `downloads card shows only the 3 newest`; `downloads card shows progress for an active item`; `a download with unknown size renders without error`; `a very long file name and text scale 1.5 do not overflow` (`MediaQuery(textScaler: TextScaler.linear(1.5))`, expect no exception); `tapping a download calls onReveal`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** both cards (signatures above); ellipsize every text.
- [ ] **Step 4: Run** `flutter test test/home_cards_test.dart` → PASS.
- [ ] **Step 5: Commit** `feat(home): privacy and downloads cards`.

---

### Task 6: Bookmarks and Recently closed cards

**Files:**
- Modify: `lib/browser/session_model.dart` (`ClosedTabStack`)
- Create: `lib/ui/start/cards/bookmarks_card.dart`, `lib/ui/start/cards/recently_closed_card.dart`
- Test: `test/closed_tab_stack_test.dart` (new), `test/home_cards_test.dart` (extend)

**Interfaces:**
- Produces: `bool ClosedTabStack.take(TabSnapshot tab)` — removes that exact entry, returns whether it was there.
- Produces: `class BookmarksCard extends StatelessWidget { const BookmarksCard({super.key, required List<Map<String, dynamic>> items, required void Function(String url) onOpen, required VoidCallback onOpenAll, VoidCallback? onHide}); }` — up to 6 newest as `SiteGlyph(host:)` + title; footer "All bookmarks".
- Produces: `class RecentlyClosedCard extends StatelessWidget { const RecentlyClosedCard({super.key, required List<TabSnapshot> tabs, required void Function(TabSnapshot) onReopen, VoidCallback? onHide}); }` — up to 4 (title + host), each with a Reopen affordance.
- Produces (main.dart, Task 7 uses it): `Future<void> _openSnapshot(TabSnapshot snapshot)` — the body of today's `_reopenClosedTab` after the pop; `_reopenClosedTab` becomes pop + `_openSnapshot`.

- [ ] **Step 1: Write failing tests**: `take removes only that entry and reports it` / `take of an unknown snapshot returns false` (in `test/closed_tab_stack_test.dart`); `bookmarks card shows at most 6 and opens a url`; `bookmarks card handles a missing title (falls back to the url)`; `recently closed card shows at most 4 and reopens the tapped one`; `very long titles ellipsize at text scale 1.5`.
- [ ] **Step 2: Run** `flutter test test/closed_tab_stack_test.dart test/home_cards_test.dart` → FAIL.
- [ ] **Step 3: Implement** `ClosedTabStack.take`, both cards, and the `_openSnapshot` refactor in `lib/main.dart` (behaviour of Ctrl+Shift+T unchanged).
- [ ] **Step 4: Run** the same command plus `flutter test test/app_features_test.dart` → PASS.
- [ ] **Step 5: Commit** `feat(home): bookmarks and recently closed cards`.

---

### Task 7: Home layout, Customize, add-shortcut tile, weather on the frame

**Files:**
- Create: `lib/ui/start/cards/home_cards_section.dart`
- Modify: `lib/main.dart` (`_normalHomeColumn`, `_topSitesAndWeather`, the bottom-right Customize button ~line 6862), `lib/ui/start/weather_card.dart`, `lib/ui/start/start_widgets.dart` (add `AddSiteTile`)
- Test: `test/home_cards_section_test.dart` (new), `test/weather_card_test.dart`, `test/widget_test.dart`

**Interfaces:**
- Consumes: all cards (Tasks 4–6), `HomeCardPrefs`, `ClosedTabStack`.
- Produces: `class HomeCardsSection extends StatefulWidget { const HomeCardsSection({super.key, required HomeCardPrefs prefs, required ValueListenable<int> blocked, required bool protectionOn, required List<DownloadItem> Function() downloads, required ValueListenable<int> downloadsRevision, required Future<List<Map<String, dynamic>>> Function() loadBookmarks, required List<TabSnapshot> closedTabs, required VoidCallback onOpenPrivacy, required void Function(DownloadItem) onRevealDownload, required VoidCallback onOpenDownloads, required void Function(String url) onOpenUrl, required VoidCallback onOpenBookmarks, required void Function(TabSnapshot) onReopenTab}); }` — Privacy always (when on); Downloads, Bookmarks and Recently closed only when they have items; wrapping grid, two per row at width ≥ 640, one per row below; loads bookmarks once in `initState`.
- Produces: `List<CinderMenuEntry<String>> homeCustomizeEntries({required HomeCardPrefs prefs, required bool weatherOn})` — check items with values `topSites`, `weather`, `privacy`, `downloads`, `bookmarks`, `recentlyClosed`, `recentPages`, then a divider and `themes` ("Themes & wallpapers…").
- Produces: `class AddSiteTile extends StatelessWidget { const AddSiteTile({super.key, required VoidCallback onTap}); }` (same size as `SiteTile`, plus icon, label "Add shortcut").

- [ ] **Step 1: Write failing tests**: `hides empty downloads, bookmarks and closed-tabs cards but keeps privacy`; `a card turned off in prefs is not shown`; `two cards per row at 760 px and one per row at 400 px` (compare `getTopLeft` of the first two cards); `homeCustomizeEntries marks the on cards as checked and ends with themes`; `a failed weather fetch still shows the card frame with its menu` (in `weather_card_test.dart`); `the new tab page shows the add-shortcut tile` (in `widget_test.dart`, next to the existing "Top Sites" assertion).
- [ ] **Step 2: Run** `flutter test test/home_cards_section_test.dart test/weather_card_test.dart test/widget_test.dart` → FAIL.
- [ ] **Step 3: Implement** the section, `homeCustomizeEntries`, `AddSiteTile`; put `WeatherCard` on `HomeCard` (title = city, weather actions, hide) keeping `kWeatherCardWidth`, `_ShowWeatherChip` and all service behaviour.
- [ ] **Step 4: Wire into `lib/main.dart`**: create one `HomeCardPrefs` in the shell state and `load()` it where `_loadCloudPreferences` runs; in `_normalHomeColumn` place `HomeCardsSection` after `_topSitesAndWeather` and before "Pick up where you left off" (hide Top sites / Recent pages blocks when their pref is off, Weather when `WeatherService` is disabled); add `AddSiteTile` (calls `_showEditShortcutDialog()`) at the end of the top-sites tiles; the Customize button opens `showCinderMenu(style: glass, entries: homeCustomizeEntries(...))` and toggles prefs / `WeatherService.instance.setEnabled`, or calls `_showAppearanceSettings()` for `themes`. Section callbacks: `onOpenPrivacy: _showShieldsSettingsDialog`, `onOpenDownloads: _showDownloadsDialog`, `onRevealDownload: _revealDownload`, `onOpenBookmarks: _showBookmarksDialog`, `onOpenUrl: (u) => _navigate(u, source: NavSource.restore)`, and `onReopenTab: (s) { if (_closedTabs.take(s)) _openSnapshot(s); }`. `_privateHomeColumn` is untouched.
- [ ] **Step 5: Run** the Step 2 command plus `flutter test` for the whole suite → PASS.
- [ ] **Step 6: Commit** `feat(home): card section, Customize menu, add-shortcut tile`.

---

### Task 8: Toolbar touches

**Files:**
- Create: `lib/ui/chrome/shield_button.dart`
- Modify: `lib/ui/chrome/chrome_widgets.dart` (`UrlBarFrame`), `lib/main.dart` (`_buildTabStrip`, `_addressBar`)
- Test: `test/shield_button_test.dart` (new), `test/url_bar_frame_test.dart` (new)

**Interfaces:**
- Produces: `class ShieldButton extends StatelessWidget { const ShieldButton({super.key, required BrowserPalette palette, required int blocked, required bool on, required VoidCallback onPressed}); }` — shield icon; count badge when `blocked > 0` (`99+` above 99); dimmed icon when `on` is false; tooltip "Protection on · N blocked on this page"; Semantics label the same.
- Consumes: `ToolbarButton` (`lib/ui/chrome/chrome_widgets.dart`), `_showTabSearch()`, `_showSiteInfo(tab)`, `RequestFilter.blockedByHost`, `RequestFilter.blockedTotal`.

- [ ] **Step 1: Write failing tests**: `shield button shows the count badge` (12 → '12'); `badge is hidden at zero`; `badge shows 99+ above 99`; `dimmed when protection is off` (tooltip text); `semantics label names the count`; `UrlBarFrame corners are 18 px` (read the `BoxDecoration.borderRadius`).
- [ ] **Step 2: Run** `flutter test test/shield_button_test.dart test/url_bar_frame_test.dart` → FAIL.
- [ ] **Step 3: Implement** `ShieldButton`; change `UrlBarFrame` radius 8 → 18 (height stays 36, focus ring unchanged).
- [ ] **Step 4: Wire into `lib/main.dart`**: in `_buildTabStrip` add a `ToolbarButton` (icon `Icons.search_rounded`, tooltip "Search tabs (Ctrl+Shift+A)") after the logo calling `_showTabSearch`; in `_addressBar` add `ShieldButton` before the key/bookmark buttons for http(s) pages only, wrapped in a `ValueListenableBuilder<int>` on `_requestFilter?.blockedTotal` (when `_requestFilter` is null show `on: false`, `blocked: 0`), with `blocked = _requestFilter?.blockedByHost[host] ?? 0` and `onPressed: () => unawaited(_showSiteInfo(tab))`.
- [ ] **Step 5: Run** the Step 2 command plus `flutter test test/tab_chip_test.dart test/tab_search_dialog_test.dart test/security_state_chrome_test.dart` → PASS.
- [ ] **Step 6: Commit** `feat(ui): rounder address bar, tab-search button, shield button`.

---

### Task 9: Main screens share one look

**Files:**
- Create: `lib/ui/chrome/screen_widgets.dart`
- Modify: `lib/main.dart` (`_showHistoryDialog`, `_buildBrowsingHistoryList`, `_buildSearchHistoryList`, `_showBookmarksDialog`), `lib/ui/downloads/downloads_window.dart` (`_GlassPanel`, `_Header`)
- Test: `test/screen_widgets_test.dart` (new)

**Interfaces:**
- Produces: `class ScreenFrame extends StatelessWidget { const ScreenFrame({super.key, required BrowserPalette palette, required Widget child, double maxWidth = 780, double maxHeight = 600}); }` — the Downloads window's glass panel look (radius 28, translucent chrome gradient, accent glow, hairline edge, solid on `high-contrast*` palettes) with **no `BackdropFilter`** and no large blurred shadow.
- Produces: `class ScreenHeader extends StatelessWidget { const ScreenHeader({super.key, required BrowserPalette palette, required IconData icon, required String title, required String subtitle, List<Widget> actions = const [], required VoidCallback onClose}); }` — the gradient icon tile, 22 px bold title, subtitle, actions, Close button (as `_Header` today).
- Produces: `class ScreenListRow extends StatefulWidget { const ScreenListRow({super.key, required BrowserPalette palette, required Widget leading, required String title, required String subtitle, Widget? trailing, required VoidCallback onTap}); }` — 56 px row, hover tint like `PanelRow`, ellipsized texts, focusable.

- [ ] **Step 1: Write failing tests**: `ScreenHeader shows title, subtitle and calls onClose`; `ScreenFrame draws no BackdropFilter` (`find.byType(BackdropFilter)` is `findsNothing`); `ScreenListRow calls onTap and shows a hover tint` (`TestGesture` hover); `ScreenListRow ellipsizes a very long title at text scale 1.5`.
- [ ] **Step 2: Run** `flutter test test/screen_widgets_test.dart` → FAIL.
- [ ] **Step 3: Implement** the three widgets.
- [ ] **Step 4: Apply**: History and Bookmarks dialogs use `ScreenFrame` + `ScreenHeader` (icons `Icons.history_rounded` / `Icons.bookmarks_outlined`) and `ScreenListRow` rows; keep their actions (Clear History button as a header action, bookmark remove button as `trailing`, row tap navigates). Replace the stale History subtitle with "Pages you visited. Synced end-to-end encrypted when you are signed in; guests keep it for this session only." Downloads window: `_GlassPanel` → `ScreenFrame`, `_Header` builds on `ScreenHeader` with its two buttons as `actions`; nothing else in that window changes.
- [ ] **Step 5: Run** `flutter test` (whole suite) → PASS.
- [ ] **Step 6: Commit** `feat(ui): History, Bookmarks and Downloads share one screen look`.

---

### Task 10: Contrast, performance and visual check

**Files:**
- Modify: `test/palette_contrast_test.dart`
- Test: `integration_test/perf_test.dart` (existing; extend only if it does not already open a menu)

- [ ] **Step 1: Add the failing test** in `test/palette_contrast_test.dart`: for every palette `ink on panelColor(p) ≥ 4.5`, `muted on panelColor(p) ≥ 4.5`, `destructiveColor(p) on panelColor(p) ≥ 4.5`; and once: white `0xE6FFFFFF` over the glass surface colours ≥ 4.5.
- [ ] **Step 2: Run** `flutter test test/palette_contrast_test.dart`; fix any palette that fails by adjusting the new colours (not the palettes). Expected: PASS.
- [ ] **Step 3: Run the full checks**: `flutter test` → all pass; `flutter analyze` → no errors or warnings (infos may remain; report the count against the 11 `info` issues in `lib/main.dart` before this work).
- [ ] **Step 4: Performance**: `flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart` (make sure the run opens the ☰ menu, a right-click menu and the home page; extend the test if not). Expected: no `LONGFRAME` over 50 ms after startup.
- [ ] **Step 5: Build and look**: `flutter build windows --release`, then `.\run_release_on_d.ps1`. Check the home page, each menu and the three screens on Cinder Light, one dark theme and one gradient theme; check a 900 px and a 600 px wide window. Note anything off in the report.
- [ ] **Step 6: Commit** `test(ui): contrast and perf coverage for the refreshed UI`.
