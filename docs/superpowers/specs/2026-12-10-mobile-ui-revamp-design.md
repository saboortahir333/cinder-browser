# Cinder Mobile: UI revamp, Cinder icon, Ash welcome animation, cityscape wallpapers

Date: 2026-12-10. Status: draft for approval. Size: a project (four parts, no new architecture, no new features).
App: `mobile/apps/cinder_mobile` (Flutter, Android first). Desktop code is not touched.

## Intent and why

The first test build of the phone app works but looks like a stock Material demo: a text field on top, an
icon row at the bottom, and a start page that is a wallpaper with the word "Cinder". It also launches with
Flutter's default icon and the label `cinder_mobile`. The owner wants it to feel like a finished, characterful
browser from the first second:

1. **Revamp the UI** so it has a point of view and matches the Cinder brand (ember, Ash the salamander).
2. **Cinder's own app icon** (the flame mark) instead of the Flutter default.
3. **A first-launch welcome animation** starring **Ash** (the owner said "rabbit"; Cinder has no rabbit, its
   mascot is Ash the fire salamander, and the owner confirmed: use Ash), shown before the browser opens.
4. **More wallpapers**, including **cityscapes**, in the mobile app only.

## Goals

- **G1. One look across every screen**: browser, start page, tab switcher, menu, account, themes and wallpapers.
- **G2. Ash and the flame are the memorable thing.** Everything else stays quiet and disciplined.
- **G3. Launcher icon and app name are Cinder's**, including Android 13 themed icons and a native splash that
  hands over to Flutter with no white flash.
- **G4. A once-only welcome (about 4 s)** that can be skipped, respects "reduce motion", and can be replayed.
- **G5. A "Cityscapes" wallpaper category** (real photos and skylines painted in code), mobile only.
- **G6. Works with every existing palette** (the 21 shared desktop palettes, light, dark and gradient). The
  redesign reads colours from the palette; only the welcome screen is always ember-dark (a brand moment).

## Non-goals

- New browser features (bookmarks, history, downloads, passwords, find in page, private tabs). Their folders
  stay empty; this is the look, not the feature list.
- iOS (cannot be built on this Windows PC). iOS icon files may be generated, not verified.
- Changes to desktop, the shared sync schema, or palette ids.
- Storing anything on the phone beyond what the README allows (see constraints).

## Anti-goals (a failure even if it "works")

- A look any Material starter app could have: default `AppBar`/`BottomAppBar`/`PopupMenuButton` chrome, one
  radius on everything, identical grey cards.
- An animation that janks, blocks the browser, or cannot be skipped.
- White-on-white or low-contrast text on any palette or wallpaper (the existing contrast tests must stay green).
- Photos that are not cityscapes, broken photo links, or photos stored on the device.
- Silent size bloat: the APK may grow by the fonts, art and icons only (target: under about 3 MB extra).

## Constraints

- Flutter/Dart only; build on what exists (`AppearanceController`, `BrowserPalette`, `Wallpaper` catalog,
  `AccountService`, `TabsController`). Mobile cannot import desktop code, so Ash is ported (copied), not shared.
- Mobile README rule: **no local storage.** The only disk writes allowed are the Keystore-protected secrets.
  The "welcome seen" flag therefore goes into the existing `SecretStore` (Android Keystore), not preferences.
- Photos are streamed from Unsplash at view time, never saved (as the existing photo wallpapers already are).
- `flutter_secure_storage`, `webview_flutter`, `supabase_flutter`, `local_auth` stay as they are.
- Build quirk found today: Kotlin incremental compile fails with the pub cache on `C:` and the project on `D:`;
  builds use `-P kotlin.incremental=false`.

## Approaches considered

| Decision | Options | Picked and why |
|---|---|---|
| Welcome animation | **A. Animate Ash in Flutter** (port the desktop `AshPainter`, add pose parameters). B. Lottie/Rive file. C. Pre-rendered video or frames. | **A.** Crisp at any resolution, no new dependency, reuses the artwork that already exists. B needs an animation tool I cannot run here and a runtime dependency; C is large and soft. Risk: live gradient painting can hitch on first use (desktop measured this); mitigated by drawing Ash in a few cached layers and testing on a phone. |
| Redesign | **A. Restyle in place with a shared design system.** B. Rebuild navigation and screens from scratch. | **A.** Same behaviour and tests, one consistent look, far lower risk. B would redo working account/sync code for no user gain. |
| Cityscapes | A. Photos only. B. Painted only. **C. Both.** | **C.** Photos look real; painted skylines work offline, are private and are the fallback if a photo cannot be verified. |
| Icon | A. `flutter_launcher_icons` package. **B. A small Pillow script kept in the repo.** | **B.** Pillow is already installed; no new package or network step; the script regenerates every size from the brand image. |

The owner handed over the "how"; these are my calls.

## Design

### Look (tokens)

Default theme becomes **Ember** (call 1 below). Other palettes feed the same slots.

| Role | Ember value | Used for |
|---|---|---|
| Ground | `#120A0A` | Welcome screen, native splash, start-page scrim |
| Chrome | `#241B17` | Dock, sheets, cards (from palette `chrome`) |
| Raised | `#17120F` | Address pill, inputs (from palette `raised`) |
| Line | `#45342B` | Hairlines (from palette `soft`) |
| Ink / Muted | `#FFF4EC` / `#B8A194` | Text |
| Ember | `#FF7A3D`, hot `#FFB347`, deep `#C8380F` | The one accent, progress, flame, highlights |

Why this is a choice and not a default: Ember is Cinder's own signature theme (it already exists on desktop),
the base is warm brown-charcoal not neutral black, and the accent appears only on the load ember, the active
tab, primary buttons and Ash. Light, blue, green and gradient themes keep working through the palette.

**Type** (bundled, no runtime download): **Bricolage Grotesque** (variable, SIL OFL) for the wordmark and
headings; **Figtree** (variable, SIL OFL) for all UI text. Scale: wordmark 40/44 (700, tight tracking), title
22/28 (600), body 15/22 (400), label 13/18 (500), caption 12/16. Sentence case everywhere, no all-caps labels.

**Shape and depth:** three radii only: 28 (dock and sheets), 20 (cards), 14 (chips and tiles). Surfaces are a
translucent tint plus a 1 px hairline, never blurred shadows (matches the desktop performance rules).

### Browser screen (bottom dock, thumb reach)

```
┌──────────────────────────────┐
│                              │
│        page content          │
│                              │
├──────────────────────────────┤
│ ╭──────────────────────────╮ │   address pill (raised): lock/shield, host, reload.
│ │ 🔒 en.wikipedia.org   ⟳  │ │   While loading, an ember line burns along its lower edge.
│ ╰──────────────────────────╯ │   Tap: pill grows to full address + "Search for …" row.
│    ‹      ›     [3]     ⋯   │   back, forward, tabs (count in a rounded square), menu
└──────────────────────────────┘
```

The dock is one rounded surface (gradient themes paint it with the palette gradient). The status bar area is
transparent over the page. Back still goes back in the page first, then leaves the app.

### Start page

```
┌──────────────────────────────┐
│   (wallpaper, softened)      │
│                              │
│        Cinder                │   Bricolage wordmark
│  ╭────────────────────────╮  │
│  │ 🔍 Search or type …    │  │   big pill, opens the address editor
│  ╰────────────────────────╯  │
│  (Wiki) (YouTube) (Maps)     │   six quick-link tiles (fixed list, my call 3)
│  (GitHub) (Reddit) (News)    │
│                         Ash  │   Ash peeks over the dock, blinks now and then
└──────────────────────────────┘
```

### Tab switcher

Two-column grid of cards (title, host, a letter badge in the page's accent), close button on each card, active
tab outlined in ember, a "New tab" button in the dock. Thumbnails are not available from the WebView.

### Menu

A bottom sheet (not the stock popup): New tab, Account and sync, Themes and wallpapers, Replay welcome. Rows
with icon chips, 56 px high, Ash banner at the top like the desktop menu's "Ash has your back".

### Account, themes and wallpapers

Same shared components: section cards, rounded lists, the same header. Wallpaper library: category chips along
the top (new **Cityscapes** chip), two-column tall tiles with the name on a scrim, preview page unchanged.

### Welcome animation (first launch only, about 4 s)

1. 0.0 s: warm-black ground, a few embers drift upward.
2. 0.4 s: Ash rises into view with a soft halo, eyes closed.
3. 1.2 s: Ash opens its eyes; the flame on its head ignites (scale up, glow pulse).
4. 2.0 s: Ash hops, tail swishes, ember burst (the website's tap reaction).
5. 2.7 s: "Cinder" rises in; line below: "Private browsing that follows you across devices."
6. 3.6 s: a warm circular reveal grows from the flame and becomes the start page.

Tap anywhere to skip (a quiet "Skip" appears at the top right). With "reduce motion": a still Ash and the
wordmark for 1.5 s, then a plain crossfade. Shown once: flag `cinder.welcome.v1` in the Keystore store. If the
store fails, the welcome is skipped (never blocks the browser). "Replay welcome" in the menu runs it again.

### Icon, name, splash

- Launcher icon: the flame mark on an ember-dark tile. Adaptive (foreground inside the 66 dp safe zone, dark
  background), a monochrome layer for Android 13 themed icons, and legacy square and round PNGs.
- App name: `Cinder` (manifest label).
- Native splash: ground colour `#120A0A` with the flame centred (also the Android 12 splash theme), so there is
  no white flash before Flutter draws the welcome.

### Cityscapes (mobile only)

New category "Cityscapes", about 12 entries:
- ~8 **photos** (Unsplash, streamed): skyline at dusk, night streets, neon rain, aerial grid, harbour skyline,
  old town rooftops, bridge at blue hour, morning fog over towers. Each is opened and looked at before it
  ships; any that is not clearly a cityscape is dropped.
- ~4 **painted skylines** (new layer in the existing wallpaper painter: layered silhouettes with lit windows):
  Midnight Skyline, Neon Rain, Golden Hour City, Dawn Haze. Ids `cinder-…`.
Ids are new and mobile-only; where a mobile-only id is not known (for example after sync to desktop) the existing
`byId` falls back to the default wallpaper.

## Verification

- Existing tests stay green (`account_test`, `appearance_test`, `widget_test`) plus `flutter analyze` clean.
- New tests: welcome shows once and not again, skip works, reduce-motion path, store-failure path; catalog has
  the Cityscapes category with unique ids and valid photo paths; contrast of the new surfaces on all palettes.
- Visual check: render the key screens (start page, browser dock, tab switcher, menu, wallpaper library, welcome
  frames) to images with the real fonts and look at them on at least Ember, Cinder Light and one gradient theme.
- Build the release APK, install check by the owner on a phone: icon, name, splash, welcome, and each screen.

## Calls made by me (not agreed with the owner)

1. Default theme becomes Ember (warm dark) instead of "follow the phone's light/dark". Themes remain switchable.
2. Fonts: Bricolage Grotesque + Figtree, fetched once from Google's public font repository (SIL OFL, about
   0.5 MB each) and bundled as app assets.
3. A fixed row of six quick links on the start page (no history is kept, so these are not personalised).
4. The address bar and navigation move to a bottom dock.
5. Welcome copy: "Private browsing that follows you across devices."
6. "Replay welcome" lives in the menu, so it can be tested again after the first run.
7. This design note and its plan (`docs/superpowers/plans/2026-12-10-mobile-ui-revamp.md`) were committed to `main` at the owner's request; implementation commits wait for another request.

## Left to the builder

Exact paddings and sizes, how Ash's layers are cached, the icon script's exact geometry, which Unsplash photos
pass the look check, animation curves and the test layout.
