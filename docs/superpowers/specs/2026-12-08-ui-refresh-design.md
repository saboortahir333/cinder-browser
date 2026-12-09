# UI refresh: one menu look, richer home cards, a nudge toward Chrome + Brave + Firefox

Date: 2026-12-08. Status: draft for approval. Size: a project (three parts, no new architecture).

## Intent and why

Cinder should feel like a finished, mainstream browser. Three things get in the way today:

1. **Menus look different everywhere.** There are three looks: the Firefox-style panels (the ☰ menu and the site panel), Material `showMenu` right-click menus with tinted icon chips, and plain Material `PopupMenuButton`s (weather card ⋯, account button, password manager "more"). The weather menu in the user's screenshot is the third kind: it takes the toolbar colour, so on a light theme it is near-white on top of the dark weather card.
2. **The home page has a weather card, top sites and recent pages, and not much else.** Data for more useful cards already exists in the app.
3. **The look is Firefox-like only.** The user wants "a little closer" to a mix of Chrome, Brave and Firefox, for the main pages (home page, main screens, menus), not a rebrand.

## Goals

- **G1. One menu component.** Every menu in the app (weather card, account button, password manager "more", all right-click menus, plus any stray Material menu) opens through one shared component that uses the ☰ panel look: rounded surface, 36 px rows, icon + label + optional shortcut/check, hover tint, dividers, red for destructive items. It has a dark "glass" variant for use over the wallpaper.
- **G2. Better home cards.** A shared card frame (title, ⋯ menu, consistent padding and radius), the weather card moved onto it, and four new cards: **Privacy** (trackers and ads blocked this session), **Downloads** (recent and in progress), **Bookmarks** (quick access), **Recently closed** (tap to reopen). A **Customize** menu turns each card on or off.
- **G3. A nudge toward the mix.**
  - From Chrome: a fully rounded address bar, a visible tab-search button, an "add shortcut" tile in top sites.
  - From Brave: a shield button in the address bar showing the blocked count for the page.
  - From Firefox: keep the pill tabs, rounded panels and "pick up where you left off" row.
- **G4. Main screens match.** The History and Bookmarks dialogs and the Downloads window get the same header, search field and row styling as the panels. Behaviour does not change.

## Non-goals

- Real internal pages (`cinder://history` etc.) or a settings page. That was approach B and is a separate project.
- Lifetime privacy statistics, "time saved" estimates, new weather features, new sync features.
- Redesigning the tab strip, window buttons, themes or wallpapers.
- Changing what any menu item does.

## Anti-goals (a failure even if it "works")

- UI stalls. `docs/performance.md` forbids `BackdropFilter`, `TextOverflow.fade`, blurred shadows and `drawShadow` on concave paths, and live-painted artwork. The glass look is a translucent gradient and a hairline border, as `FrostedSurface` already does.
- A menu you cannot use with the keyboard or Narrator, or that loses today's focus rings and labels.
- White-on-dark or dark-on-dark clashes on any palette, including the high-contrast ones.
- Any new card or menu that fails the palette contrast test.

## Constraints

- Flutter/Dart only, built on what exists: `showAnchoredPanel`, `PanelRow`, `PanelDivider`, `MenuAction`/`MenuSeparator` (`lib/ui/chrome/panels.dart`), `FrostedSurface` (`lib/ui/start/start_widgets.dart`), `BrowserPalette` and `ChromeColors` (`lib/models/browser_palette.dart`, `lib/ui/chrome/chrome_widgets.dart`).
- Private windows keep their current home page (the private hero and search box, no cards).
- Card on/off choices are stored in `PrefsStore` like `weather.enabled`. For guests that means they reset each launch (known gap, not fixed here).
- Windows only.

## Approaches considered

| | What | Trade-off |
|---|---|---|
| **A (chosen)** | Restyle in place: shared menu, card frame and new cards, small toolbar touches, restyled screens | Lowest risk, keeps the performance rules, no new architecture |
| B | Build real internal pages as HTML, like Chrome and Firefox | Most Chrome-like, but needs a page host, messaging and sync wiring: several times larger |
| C | Menus and weather card only | Smallest, but not the redesign asked for |

The user picked A.

## Design

### 1. Shared menu (`lib/ui/chrome/cinder_menu.dart`, new)

- `Future<T?> showCinderMenu<T>(BuildContext, {required BrowserPalette palette, Rect? anchor, Offset? at, required List<CinderMenuEntry<T>> entries, CinderMenuStyle style})`. Pass either `anchor` (opens under it, aligned left or right, clamped to the window, flips above if no room) or `at` (cursor position for right-click menus, flips to stay on screen).
- Entries: item (id/value, icon, label, optional shortcut, optional check, destructive, disabled) and divider. Existing `MenuAction`/`MenuSeparator` stay for the ☰ panel; the new entry type covers the rest.
- Rendering reuses `PanelRow` and the panel surface (made public and extended with `destructive`). Two styles: `panel` (today's ☰ look) and `glass` (translucent dark surface for use over wallpaper cards, light text, no blur).
- Behaviour: closes on outside click, Esc and selection; Up/Down/Home/End move focus, Enter or Space picks; Semantics label per row; the existing fade+scale open animation, off when animations are disabled.
- Replaces: weather card ⋯ (`glass`), account button, password manager "more", `_showBrowserContextMenu` and its callers (page, tab, bookmark, shortcut, home-page menus), `site_permissions_ui.dart` if it uses a Material menu. `popupMenuTheme` in `lib/main.dart` is also changed to the same colours and shape as a safety net for any Material menu that remains.

### 2. Home cards (`lib/ui/start/cards/`, new)

- `HomeCard`: glass frame (radius 20, `FrostedSurface`), header row with a title and a ⋯ button that opens a `glass` menu (each card contributes "Hide this card" plus its own items), body slot, optional footer link. Flat; no blur or shadows. Hover raises the tint only.
- Cards and data:

| Card | Shows | Data | Click |
|---|---|---|---|
| Privacy | Big count "trackers and ads blocked this session", "on guard" state | `RequestFilter.blockedTotal` (a `ValueNotifier<int>`); count is 0 when protection is off | Opens Privacy and security settings |
| Downloads | Up to 3 latest items, progress bar for active ones | `DownloadService.instance.items`, `activeDownloadsCount` | Row opens file location; footer opens the Downloads window |
| Bookmarks | Up to 6 most recent, favicon + title | `BookmarkService.fetchBookmarks(limit: 6)` | Opens the page; footer opens the Bookmarks dialog |
| Recently closed | Up to 4 closed tabs, title + host | `ClosedTabStack.items` (needs a small new method to remove one chosen entry) | Reopens that tab; hidden when empty |
| Weather (existing) | Unchanged content | `WeatherService` | Menu moves to the shared component |

- Layout inside the existing 760 px column: row 1 stays top sites (+ add-shortcut tile) with weather at right. Row 2 is a wrapping grid of the other cards (two per row at width 640 or more, one per row below). Row 3 stays "Pick up where you left off". Empty cards are hidden, except Privacy.
- **Customize**: the existing "Customize" button at the bottom right of the home page opens a `glass` menu with check items (Top sites, Weather, Privacy, Downloads, Bookmarks, Recently closed, Recent pages) and an entry that opens the existing themes and wallpapers dialog. Choices are stored as `home.card.<id>` booleans in `PrefsStore`, default on.

### 3. Toolbar touches (`lib/main.dart`, `lib/ui/chrome/chrome_widgets.dart`)

- `UrlBarFrame`: corner radius 8 to 18 (height stays 36); focus ring unchanged.
- A tab-search button at the start of the tab strip, after the logo, calling the existing `_showTabSearch` (shortcut Ctrl+Shift+A unchanged). Tooltip names the shortcut.
- A shield button at the right end of the address bar: shield icon with the current page's blocked count (`RequestFilter.blockedByHost[host]`), count hidden at 0; click opens the site panel at its protection section. Hidden on pages that are not http(s).
- The menu and everything else on the toolbar stay as they are.

### 4. Main screens

History dialog, Bookmarks dialog and the Downloads window get the panel look: same header (icon, title, close), same search field style, `PanelRow`-style rows with hover tint, same empty states. No behaviour or data changes.

## Verification

- Unit/widget tests: the new menu (open at anchor and at a point, keyboard, Esc, flip at screen edges, reduced motion, destructive and disabled items), `HomeCard` and each card (data, empty, tap), Customize persistence, the shield button count. Existing `panels_test`, `weather_card_test`, `palette_contrast_test` stay green; the contrast test also covers the new glass surfaces and card text on every palette.
- No `PopupMenuButton` or `showMenu` left in `lib/` (a grep check in a test).
- Performance: run the existing perf benchmark (`integration_test/perf_test.dart`); no frame over 50 ms after startup, including opening menus and the home page.
- Visual check: run the release build with `run_release_on_d.ps1` on at least the default light theme, one dark theme and one gradient theme, and look at the home page and each menu.

## Calls made by me (not agreed with the user)

1. Privacy card shows this session only; lifetime totals are out because guests persist nothing and prefs sync is one record.
2. The four new cards were picked because their data already exists; the user was shown this list and chose approach A.
3. Right-click menus lose the tinted icon chips and use the ☰ row look.
4. The shield button and the tab-search button are my reading of "a little Brave and Chrome".
5. Card choices default to on; the Recently closed card hides itself when empty.
6. History/Bookmarks/Downloads get a restyle only, with no new features.
7. The design doc is not committed, because the user has not asked for commits.

## Left to the builder

Exact paddings and type sizes inside cards, icon choices, the final name and file split of the menu entry types, how the shield button's panel anchor is wired, and the test layout.
