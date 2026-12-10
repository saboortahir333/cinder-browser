# Cinder Mobile UI Revamp Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the Cinder phone app a distinctive ember look, Cinder's own icon and name, a once-only Ash welcome animation, and a Cityscapes wallpaper category.

**Architecture:** Restyle in place. One token/theme layer (`core/theme`) feeds every screen; Ash is ported from desktop as an animatable painter (`shared/brand`); the welcome is a gate in front of `BrowserPage`; the address bar and navigation merge into a bottom dock; wallpapers gain a category and a skyline paint layer. No new packages.

**Tech Stack:** Flutter 3.44 / Dart 3.12, `flutter_secure_storage` (existing), bundled variable fonts, Pillow script for icons, Android XML resources.

**Spec:** `docs/superpowers/specs/2026-12-10-mobile-ui-revamp-design.md`

**Working directory for every command:** `D:\saboor_browser\mobile\apps\cinder_mobile` (call it `APP`). Run Flutter as `flutter test`, `flutter analyze`. **Commits:** the owner asked for this plan and the design note to be committed to `main`; commit implementation work only when the owner asks, and never push without being asked.

## Global Constraints

- Flutter/Dart only; no new pub packages; mobile code never imports desktop code (Ash is copied).
- No local storage: the only disk write is the welcome flag, key `cinder.welcome.v1`, through `SecretStore` (Android Keystore).
- Radii exactly 28 (dock, sheets), 20 (cards), 14 (chips, tiles). Surfaces: translucent tint + 1 px hairline, no blurred shadows, no `BackdropFilter`.
- Fonts: **Bricolage Grotesque** (wordmark, headings) and **Figtree** (all UI text), bundled as assets, never fetched at runtime. Sentence case, no all-caps labels.
- Ember values: ground `#120A0A`, ember `#FF7A3D`, hot `#FFB347`, deep `#C8380F`. Palette ids and the 21 shared palettes are unchanged; screens read colours from the palette.
- Welcome is about 4 s: 0.0 embers, 0.4 Ash rises (eyes closed), 1.2 eyes open + flame ignites, 2.0 hop + ember burst, 2.7 wordmark + "Private browsing that follows you across devices.", 3.6 circular reveal into the start page. Tap anywhere skips. Reduce motion: still Ash + wordmark 1.5 s, crossfade.
- App label `Cinder`. Default theme Ember, not follow-system (set in `CinderApp`, the controller's own default stays).
- Photos stream from `images.unsplash.com`, never saved. APK may grow by fonts, art and icons only (about 3 MB).
- Existing tests keep their text and semantics labels: `Cinder` (new-tab wordmark, once), `Wallpapers` tab, `Aurora wallpaper`, `Set as wallpaper`, `Cinder originals`.
- Build flag: `-P kotlin.incremental=false` (Kotlin cache breaks with pub cache on C: and project on D:).

## Review Focus

1. Keystore read or write throws or hangs on first run: the welcome must be skipped and the browser must open (Task 3 test).
2. System font scale 2.0 on a 320 dp-wide screen: dock, menu sheet, start page and tab card must not overflow (Tasks 4, 5 and 6 tests).
3. Hardware Back during the welcome skips it (does not exit the app) and the welcome never returns after it finished (Task 3 test).
4. A 300-character title or host with emoji and right-to-left text in a tab card and in the address pill ellipsizes, no overflow (Tasks 4, 6 tests).
5. A photo wallpaper that fails to load (offline, 404) shows the placeholder and the start-page text stays readable (Task 8 test).

---

## Order and dependencies

```
Task 1 tokens/fonts/theme ──┬─> Task 2 Ash ──┬─> Task 3 welcome ──┐
                            │                ├─> Task 4 dock/menu ─┼─> Task 5 start page ─┐
                            │                │                     └─> Task 6 tabs ───────┤
                            ├─> Task 7 shared page widgets + appearance + account ───────────┤
                            ├─> Task 8 cityscapes (independent of 2-6; needs Task 1) ────────┤
                            └─> Task 9 icon/name/splash (fully independent) ─────────────────┴─> Task 10 verify + build + serve
```

Do Tasks in numeric order unless a step blocks (for example the Unsplash browsing in Task 8 waiting on the owner to allow the site): Tasks 8 and 9 can then move ahead of 5 to 7. Task 6 adopts `CinderPage` from Task 7 at the end of Task 7.

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Live Ash painting hitches on first use (desktop measured about 250 ms from shader compilation) | Static layers cached in one `ui.Picture`; `RepaintBoundary`; judge on a phone, and if it hitches pre-render Ash frames to an image sequence |
| Font download fails or is slow on this PC (Gradle took minutes at about 0.25 MB/s) | Download once, verify TTF header and size, keep files in `assets/fonts`; if blocked, fall back to the system sans and tell the owner |
| Unsplash ids unverifiable or site access refused | Ship fewer photos and more painted skylines; the category threshold is 10 entries, not 8 photos |
| Android 12+ splash differs from the Flutter welcome | Both use `#120A0A` and the same flame, so the hand-over is a cross-fade, not a flash |
| Kotlin incremental compile failure on this machine | Always build with `-P kotlin.incremental=false` |
| Restyle breaks existing behaviour (account forms, back handling) | Account forms are wrapped, not rewritten; the existing 60+ tests run after every task |
| Over-long first build (Gradle cache now warm; last release build took about 5 min) | Run the build in the background and keep working on checks |

## Acceptance checklist (the owner's four asks)

- [ ] **UI is no longer basic:** dock, pill with ember load line, designed start page, card tab grid, bottom-sheet menu, restyled account and appearance, all on the shared tokens; shown in rendered screenshots on Ember, Cinder Light and one gradient theme.
- [ ] **App icon is Cinder's:** launcher shows the flame on the dark tile (and a themed variant on Android 13); app name `Cinder`; `aapt2 dump badging` confirms label and icon.
- [ ] **Ash welcome plays on first launch only**, before the start page, can be skipped, respects reduce motion, and replays from the menu.
- [ ] **Cityscapes in the wallpaper library**, mobile only, at least 10 entries, none of the photos broken.
- [ ] `flutter analyze` clean, `flutter test` all green, release APK built and downloadable at `http://192.168.100.62:8080/CinderBrowser.apk` with a matching checksum.

---

## File structure

| File | Responsibility |
|---|---|
| `pubspec.yaml`, `assets/fonts/*.ttf`, `assets/brand/cinder-mark.png` | Declare fonts and the flame image |
| `lib/core/theme/cinder_tokens.dart` (new) | `CinderRadii`, `CinderFonts`, `EmberColors` |
| `lib/core/appearance/palette_theme.dart` (mod) | Apply fonts and component themes |
| `lib/core/appearance/appearance_controller.dart` (mod) | `followSystem` constructor argument |
| `lib/shared/brand/ash.dart` (new) | `AshPose`, `AshPainter`, `AshView`, `AshIdle` |
| `lib/shared/widgets/ember_progress.dart` (new) | `EmberProgressLine` |
| `lib/shared/widgets/cinder_page.dart` (new) | `CinderPage` scaffold, `SectionCard` used by account/appearance/tabs |
| `lib/features/welcome/{welcome_store,welcome_page,welcome_gate}.dart` (new) | Flag, animation, gate |
| `lib/features/browser/{browser_dock,menu_sheet}.dart` (new), `browser_page.dart` (mod) | Dock and menu |
| `lib/features/address_bar/address_bar.dart` (mod) | Pill look, ember progress, external focus node |
| `lib/features/newtab/{new_tab_view,quick_links}.dart` | Start page |
| `lib/features/tabs/{tab_card,tab_switcher_page}.dart` | Tab grid |
| `lib/features/appearance/*`, `lib/features/auth/account_page.dart` (mod) | Restyle on shared widgets |
| `lib/core/appearance/{wallpaper_catalog,cinder_wallpapers}.dart` (mod), `skyline_painter.dart` (new) | Cityscapes |
| `tool/make_icons.py` (new), `android/app/src/main/res/**`, `AndroidManifest.xml` | Icon, splash, label |
| `test/*.dart` | One test file per task, named below |

---

### Task 1: Fonts, tokens and theme

**Files:** Modify `pubspec.yaml`, `lib/core/appearance/palette_theme.dart`, `lib/core/appearance/appearance_controller.dart`, `lib/app.dart`. Create `lib/core/theme/cinder_tokens.dart`, `assets/fonts/BricolageGrotesque-Variable.ttf`, `assets/fonts/Figtree-Variable.ttf`, `assets/brand/cinder-mark.png` (copy of `D:\saboor_browser\assets\newtab\cinder-mark.png`), `test/theme_test.dart`.

**Interfaces:**
- Produces: `abstract final class CinderRadii { static const double sheet = 28, card = 20, chip = 14; }`; `abstract final class CinderFonts { static const String display = 'Bricolage Grotesque', ui = 'Figtree'; }`; `abstract final class EmberColors { static const Color ground, ember, hot, deep; }` (values above); `AppearanceController({BrowserPalette? palette, Wallpaper? wallpaper, bool followSystem = true})`.

- [ ] **Step 1: Write failing tests** in `test/theme_test.dart`: `themeFromPalette uses Figtree for body text and Bricolage Grotesque for display styles` (assert `theme.textTheme.bodyMedium?.fontFamily == CinderFonts.ui`, `displaySmall`/`headlineSmall` family `CinderFonts.display`); `AppearanceController followSystem false starts on the chosen palette` (`AppearanceController(palette: ember, followSystem: false).paletteFor(Brightness.light).id == 'ember'`); `default controller still follows the phone` (existing behaviour).
- [ ] **Step 2: Run** `flutter test test/theme_test.dart` → FAIL (symbols missing).
- [ ] **Step 3: Fetch fonts** (state source to the owner: Google's public repo, SIL OFL): `curl -L -o assets/fonts/BricolageGrotesque-Variable.ttf "https://github.com/google/fonts/raw/main/ofl/bricolagegrotesque/BricolageGrotesque%5Bopsz%2Cwdth%2Cwght%5D.ttf"` and `.../ofl/figtree/Figtree%5Bwght%5D.ttf` to `assets/fonts/Figtree-Variable.ttf`. Check each is a TTF (starts with bytes `00 01 00 00`) and under 1.5 MB. Declare both families under `flutter: fonts:` and `assets/brand/` under `assets:` in `pubspec.yaml`.
- [ ] **Step 4: Implement** tokens file; in `themeFromPalette` set `fontFamily: CinderFonts.ui`, build `textTheme` copying Material's and overriding display/headline/title styles with `CinderFonts.display`; add `bottomSheetTheme` (top radius `CinderRadii.sheet`, colour `chrome`), `snackBarTheme` floating with radius `CinderRadii.chip`, `inputDecorationTheme` unchanged. Add the `followSystem` argument to `AppearanceController` (initialises `_followSystem`). In `CinderApp` create `AppearanceController(palette: kPalettes.firstWhere((p) => p.id == 'ember'), followSystem: false)`.
- [ ] **Step 5: Run** `flutter test` (whole suite) → all PASS, including existing appearance tests.

### Task 2: Ash, animatable

**Files:** Create `lib/shared/brand/ash.dart`, `test/ash_test.dart`. Source artwork to port: `D:\saboor_browser\lib\ui\brand\ash_mascot.dart` (`AshPainter`, 440 x 400 view box).

**Interfaces:**
- Produces:
  - `class AshPose { const AshPose({double eyeOpen = 1, double lookX = 0, double lookY = 0, double bob = 0, double squash = 0, double tailSwing = 0, double flame = 1, double glow = 1}); static AshPose lerp(AshPose a, AshPose b, double t); }` (all fields `final double`, ranges: eyeOpen 0..1, look -1..1, tailSwing -1..1, flame 0..1.2, glow 0..1).
  - `class AshPainter extends CustomPainter { AshPainter({required ValueListenable<AshPose> pose, ui.Image? flame}) : super(repaint: pose); }`
  - `class AshView extends StatefulWidget { const AshView({super.key, required ValueListenable<AshPose> pose, double height = 160, String? semanticLabel}); }` loads `assets/brand/cinder-mark.png` once and passes it to the painter; wraps in `RepaintBoundary`.
  - `class AshIdle extends StatefulWidget { const AshIdle({super.key, double height = 120}); }` loops blink every ~5 s, slow breathing bob and tail sway; static pose when `MediaQuery.disableAnimationsOf(context)` is true.

- [ ] **Step 1: Write failing tests** in `test/ash_test.dart`: `AshPose.lerp returns endpoints at 0 and 1`; `AshPainter paints every pose extreme without throwing` (record to a `PictureRecorder` for eyeOpen 0 and 1, flame 0 and 1.2, null flame image); `shouldRepaint is false for the same listenable and the flame image unchanged`; `AshIdle renders and does not animate when animations are disabled` (pump with `MediaQuery(disableAnimations: true)`, `tester.hasRunningAnimations` false).
- [ ] **Step 2: Run** `flutter test test/ash_test.dart` → FAIL.
- [ ] **Step 3: Port and implement** in `ash.dart`: record the static parts (back legs, body, belly, blotches, front legs, head, cheeks, nostrils, smile) once into a cached `ui.Picture` in view-box coordinates and replay it each frame inside a canvas transform built from `bob` and `squash`; draw per frame: halo (scaled by `glow`), shadow, tail (rotated about its base by `tailSwing`), eyes (height scaled by `eyeOpen`, iris offset by `lookX/lookY`), flame image (scaled by `flame` about its base). Keep the colours and geometry of the desktop painter.
- [ ] **Step 4: Run** `flutter test test/ash_test.dart` → PASS.

### Task 3: Welcome (store, animation, gate)

**Files:** Create `lib/features/welcome/welcome_store.dart`, `welcome_page.dart`, `welcome_gate.dart`, `test/welcome_test.dart`. Modify `lib/app.dart`, `lib/main.dart`.

**Interfaces:**
- Consumes: `SecretStore` (`read/write`), `AshView`, `AshPose`, `EmberColors`.
- Produces:
  - `class WelcomeStore { WelcomeStore(SecretStore store); static const String key = 'cinder.welcome.v1'; Future<bool> hasSeen(); Future<void> markSeen(); }` — `hasSeen()` returns **true** if the read throws or takes longer than 2 s; `markSeen()` swallows errors.
  - `class WelcomePage extends StatefulWidget { const WelcomePage({super.key, required VoidCallback onFinished}); static const Duration totalDuration = Duration(milliseconds: 4000); static Route<void> route(); }` — `route()` pushes the page and pops itself when finished (used by "Replay welcome").
  - `class WelcomeGate extends StatefulWidget { const WelcomeGate({super.key, required WelcomeStore store, required Widget child}); }` — shows an `EmberColors.ground` box while reading the flag, then `child` if seen, else `WelcomePage`; on finish or skip calls `markSeen()` then reveals `child` with a circular reveal (`ClipPath` growing from the flame position).
  - `CinderApp({required AccountService account, required WelcomeStore welcome})` wraps `home: WelcomeGate(store: welcome, child: const BrowserPage())`; `main.dart` builds `WelcomeStore(secrets)`.

- [ ] **Step 1: Write failing tests** in `test/welcome_test.dart` (use `MemorySecretStore`): `hasSeen is false then true after markSeen`; `hasSeen returns true when the store throws` (Review Focus 1); `hasSeen returns true when the store never answers` (fake async 3 s); `gate shows the child immediately when already seen`; `gate shows the welcome when not seen, and the flag is written when it finishes`; `tapping the welcome skips it and writes the flag`; `Back during the welcome skips it instead of exiting` (`tester.binding.handlePopRoute()` → child visible) and `welcome does not show again after finishing` (Review Focus 3); `with disableAnimations the welcome ends after about 1.5 s` and shows `Cinder` text.
- [ ] **Step 2: Run** `flutter test test/welcome_test.dart` → FAIL.
- [ ] **Step 3: Implement** the three files. Timeline: one `AnimationController` of `WelcomePage.totalDuration`; derive `AshPose` and the text/halo/embers from `Interval`s at the Global Constraints times (eyes open at 1.2 s, hop at 2.0 s as a `bob`/`squash` impulse). Embers: ~40 particles seeded `Random(7)` painted in one `CustomPainter`. Show a quiet "Skip" `TextButton` top right. Wrap in `PopScope(canPop: false, onPopInvokedWithResult: skip)`. Copy: "Cinder" (Bricolage 700, size 44) and "Private browsing that follows you across devices." (Figtree 15, ink at 80%).
- [ ] **Step 4: Run** `flutter test` → all PASS.

### Task 4: Dock, address pill, ember progress, menu sheet

**Files:** Create `lib/shared/widgets/ember_progress.dart`, `lib/features/browser/browser_dock.dart`, `lib/features/browser/menu_sheet.dart`, `test/dock_test.dart`. Modify `lib/features/address_bar/address_bar.dart`, `lib/features/browser/browser_page.dart`.

**Interfaces:**
- Produces:
  - `class EmberProgressLine extends StatelessWidget { const EmberProgressLine({super.key, required double? value, double height = 2}); }` (null = nothing drawn; gradient `EmberColors.deep → ember → hot`).
  - `AddressBar` gains `double? progress` and `FocusNode? focusNode`; same `url`, `onSubmit`, `fillColor`; pill height 48, fully rounded, `TextField` kept (existing tests rely on it); draws `EmberProgressLine(value: progress)` on its lower edge.
  - `class BrowserDock extends StatelessWidget { const BrowserDock({super.key, required String? url, required double? progress, required bool canGoBack, required bool canGoForward, required bool canReload, required int tabCount, required Gradient? gradient, Color? pillFill, FocusNode? addressFocus, required ValueChanged<String> onSubmit, required VoidCallback onBack, onForward, onReload, onTabs, onMenu}); }` — takes primitives, never a `BrowserTab` (tabs need a WebView platform and cannot be built in tests). Tab count renders `99+` above 99.
  - `Future<void> showCinderMenu(BuildContext context, {required VoidCallback onNewTab, required VoidCallback onAccount, required VoidCallback onAppearance, required VoidCallback onReplayWelcome})` — bottom sheet, rows "New tab", "Account and sync", "Themes and wallpapers", "Replay welcome", Ash banner on top (`AshView` static pose).
- `BrowserPage`: remove the top bar, the `BottomAppBar` and the `PopupMenuButton`; body = `Column(Expanded(page stack), BrowserDock)`; status bar transparent via `AnnotatedRegion<SystemUiOverlayStyle>`; keep the `PopScope` back behaviour; `onReplayWelcome` pushes `WelcomePage.route()`.

- [ ] **Step 1: Write failing tests** in `test/dock_test.dart`: `back is disabled when it cannot go back`; `tab count shows 99+ above 99`; `pill shows the host only and an ember line while loading` (`find.byType(EmberProgressLine)` present when `progress: 0.4`, absent when null); `menu sheet lists the four actions and calls back` (tap each); `a 300 character host with emoji and RTL text does not overflow` and `font scale 2.0 at 320 dp wide does not overflow` for the dock and for the open menu sheet (use `tester.view.physicalSize`, `MediaQuery(textScaler: TextScaler.linear(2))`, assert `tester.takeException` is null) (Review Focus 2, 4).
- [ ] **Step 2: Run** `flutter test test/dock_test.dart test/widget_test.dart` → FAIL / existing PASS.
- [ ] **Step 3: Implement** the widgets and restyle `AddressBar` (keep `UrlPolicy.displayHost`, insecure lock-open icon in `error` colour, select-all on focus). Gradient themes paint the dock with `palette.chromeGradient`, solid themes with `chrome` plus a 1 px `soft` top hairline; dock top radius `CinderRadii.sheet`.
- [ ] **Step 4: Run** `flutter test` → all PASS; `flutter analyze` → no issues.

### Task 5: Start page and quick links

**Files:** Create `lib/features/newtab/quick_links.dart`, `test/newtab_test.dart`. Modify `lib/features/newtab/new_tab_view.dart`, `lib/features/browser/browser_page.dart` (wire callbacks).

**Interfaces:**
- Produces: `class QuickLink { const QuickLink(this.name, this.uri, this.color); final String name; final Uri uri; final Color color; }` and `const List<QuickLink> kQuickLinks` with exactly six: Wikipedia `https://www.wikipedia.org/`, YouTube `https://www.youtube.com/`, OpenStreetMap `https://www.openstreetmap.org/`, GitHub `https://github.com/`, Reddit `https://www.reddit.com/`, BBC News `https://www.bbc.com/news`. `NewTabView({super.key, VoidCallback? onSearchTap, ValueChanged<Uri>? onOpenLink})`.

- [ ] **Step 1: Write failing tests** in `test/newtab_test.dart`: `there are six quick links and every one is allowed by UrlPolicy` (`UrlPolicy.checkNavigation(uri.toString(), NavSource.link).isBlocked` false); `tapping a tile calls onOpenLink with its uri`; `tapping the search pill calls onSearchTap`; `wordmark Cinder appears once`; `font scale 2.0 at 320 dp wide does not overflow` (Review Focus 2).
- [ ] **Step 2: Run** `flutter test test/newtab_test.dart` → FAIL.
- [ ] **Step 3: Implement**: wallpaper + soften scrim as today; centred column: wordmark (Bricolage 700, 44), a 52 px search pill (`Semantics(button: true, label: 'Search or type an address')`), then a `Wrap` of tiles (64 dp rounded squares radius `CinderRadii.chip`, letter badge, name below, ellipsized). `AshIdle(height: 110)` bottom-right above the dock. In `BrowserPage`: `onSearchTap` → `_addressFocus.requestFocus()`; `onOpenLink` → `_tabs.submit(uri.toString())`.
- [ ] **Step 4: Run** `flutter test` → all PASS.

### Task 6: Tab switcher

**Files:** Create `lib/features/tabs/tab_card.dart`, `test/tab_card_test.dart`. Modify `lib/features/tabs/tab_switcher_page.dart`, create/use `lib/shared/widgets/cinder_page.dart` (Task 7 creates it first if working in order; here use a plain `Scaffold` and switch in Task 7).

**Interfaces:**
- Produces: `class TabCard extends StatelessWidget { const TabCard({super.key, required String title, required String subtitle, required bool selected, required VoidCallback onTap, required VoidCallback onClose}); }` — radius `CinderRadii.card`, letter badge from the subtitle's first character, `selected` draws a 2 px `EmberColors.ember` outline, close button `Semantics(label: 'Close tab')`.

- [ ] **Step 1: Write failing tests** in `test/tab_card_test.dart`: `shows title, host and badge letter`; `tap and close call their callbacks`; `selected card has the ember outline` (find `DecoratedBox` with border colour); `a 300 character title with emoji and RTL text ellipsizes without overflow` and `font scale 2.0 does not overflow` (Review Focus 2, 4).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `TabCard`; rebuild `TabSwitcherPage` as a two-column grid of `TabCard` with a "New tab" `FilledButton.icon` at the bottom and the count in the header ("3 tabs"/"1 tab"); same controller calls as today (`select`, `close`, `newTab`).
- [ ] **Step 4: Run** `flutter test` → all PASS.

### Task 7: Appearance, wallpaper library and account restyle

**Files:** Create `lib/shared/widgets/cinder_page.dart`, `test/cinder_page_test.dart`. Modify `lib/features/appearance/{appearance_page,wallpaper_preview_page}.dart`, `lib/features/auth/account_page.dart`, `lib/features/tabs/tab_switcher_page.dart` (adopt `CinderPage`).

**Interfaces:**
- Produces: `class CinderPage extends StatelessWidget { const CinderPage({super.key, required String title, required Widget body, List<Widget> actions = const [], PreferredSizeWidget? bottom}); }` (Bricolage title 26, rounded back chip, `SafeArea`); `class SectionCard extends StatelessWidget { const SectionCard({super.key, String? title, required Widget child}); }` (radius `CinderRadii.card`, `raised` fill, 1 px `soft` border).

- [ ] **Step 1: Write failing tests** in `test/cinder_page_test.dart`: `CinderPage shows the title and a back button that pops`; `SectionCard shows its title and child`. Existing `appearance_test` widget tests must keep passing unchanged (labels in Global Constraints).
- [ ] **Step 2: Run** → FAIL (new), existing PASS.
- [ ] **Step 3: Implement** `CinderPage`/`SectionCard`; wrap Appearance (keep `DefaultTabController` with tabs `Themes` and `Wallpapers`, restyled as a rounded segmented bar), the soften slider in a `SectionCard`, wallpaper category chips with radius `CinderRadii.chip` and the ember selected colour, wallpaper grid two columns (`childAspectRatio` 0.62) with the name on a scrim; palette cards radius `CinderRadii.card`; preview page button styled with ember; `AccountPage` body unchanged inside `CinderPage(title: 'Account')`.
- [ ] **Step 4: Run** `flutter test` → all PASS (existing 60+ and new).

### Task 8: Cityscapes

**Files:** Create `lib/core/appearance/skyline_painter.dart`, `test/cityscapes_test.dart`. Modify `lib/core/appearance/cinder_wallpapers.dart`, `lib/core/appearance/wallpaper_catalog.dart`.

**Interfaces:**
- Produces: `class Skyline { const Skyline({required int layers, required Color silhouette, required Color windowLight, double windowDensity = 0.35, int seed = 3}); }`; `CinderWallpaperSpec` gains `final Skyline? skyline` (default null, category `'Cityscapes'` for the new ones); `void paintSkyline(Canvas canvas, Size size, Skyline skyline)` called by the wallpaper painter after the blobs and before the grain; four specs added to `CinderWallpapers.library`: ids `midnight-skyline`, `neon-rain`, `golden-hour-city`, `dawn-haze` (catalog ids `cinder-…`); `WallpaperCatalog.categories` gains `'Cityscapes'` right after `'Cinder originals'`; about eight `Wallpaper.photo` entries with ids `photo-city-*`.

- [ ] **Step 1: Write failing tests** in `test/cityscapes_test.dart`: `Cityscapes category has at least 10 wallpapers with unique ids`; `every painted cityscape has a skyline and every photo cityscape has a photo path`; `skyline painter draws without throwing at 360x800 and 1080x2400`; `dark skylines ask for light text`; `a photo that fails to load shows the placeholder and the start page text stays` (pump `NewTabView` with a photo cityscape selected; test HTTP returns an error; assert `Cinder` text found and no exception) (Review Focus 5); existing `appearance_test` "ids are unique" and "listed category" still pass.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `paintSkyline`: `layers` bands of rectangles with random heights (seeded `Random(skyline.seed)`), darker and shorter toward the back, a few spires, lit windows as small rects with `windowDensity`. Add the four specs: Midnight Skyline (deep navy, teal windows), Neon Rain (violet/magenta blobs, cyan and pink windows), Golden Hour City (amber sky, warm windows, `isLight: false`), Dawn Haze (peach/lilac, light silhouettes, `isLight: true`).
- [ ] **Step 4: Find and verify photos.** Open `https://unsplash.com/s/photos/cityscape`, `…/night-city`, `…/city-skyline` in the built-in browser (ask the owner to allow the site if prompted) and collect `images.unsplash.com/photo-…` ids. For each candidate: `curl -s -o <scratchpad>\c.jpg "https://images.unsplash.com/<id>?auto=format&fit=crop&w=480&h=960&q=65"`, confirm HTTP 200, open the image with the Read tool and keep it only if it clearly shows a city skyline or street scene. Keep eight (names and one-line subtitles written for each); if fewer than six pass, ship fewer and add painted skylines to keep the category above ten.
- [ ] **Step 5: Run** `flutter test` → all PASS.

### Task 9: Icon, app name and native splash

**Files:** Create `tool/make_icons.py`; generate `android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` and `ic_launcher_round.png` (48, 72, 96, 144, 192 px), `drawable-{mdpi..xxxhdpi}/ic_launcher_foreground.png` and `ic_launcher_monochrome.png` (108, 162, 216, 324, 432 px), `drawable-nodpi/splash_flame.png`, `mipmap-anydpi-v26/ic_launcher.xml` and `ic_launcher_round.xml`, `values/colors.xml`, `values-v31/styles.xml`. Modify `AndroidManifest.xml`, `drawable/launch_background.xml`, `drawable-v21/launch_background.xml`.

**Interfaces:**
- Produces: `python tool/make_icons.py <source_png>` (source `D:\saboor_browser\cinder-mark-transparent.png`) crops the flame to its alpha bounds, centres it inside the 66/108 safe zone on `#1B120F`, and writes every file above. Colours: `ic_launcher_background` = `#1B120F`, `cinder_ground` = `#120A0A`.

- [ ] **Step 1: Write the script** with Pillow 12 (installed); keep it deterministic (no randomness).
- [ ] **Step 2: Run** `python tool/make_icons.py "D:\saboor_browser\cinder-mark-transparent.png"`, then verify: every listed PNG exists with the stated size (`python -c` loop using Pillow), and the foreground has a non-transparent centre and fully transparent corners.
- [ ] **Step 3: Edit** the manifest: `android:label="Cinder"`, `android:icon="@mipmap/ic_launcher"`, `android:roundIcon="@mipmap/ic_launcher_round"`. Adaptive XML: `<adaptive-icon><background android:drawable="@color/ic_launcher_background"/><foreground android:drawable="@drawable/ic_launcher_foreground"/><monochrome android:drawable="@drawable/ic_launcher_monochrome"/></adaptive-icon>`. `launch_background.xml` (both): `layer-list` with `@color/cinder_ground` and a centred `@drawable/splash_flame` bitmap. `values-v31/styles.xml`: `LaunchTheme` with `android:windowSplashScreenBackground=@color/cinder_ground` and `android:windowSplashScreenAnimatedIcon=@drawable/splash_flame`; also make `NormalTheme` window background `@color/cinder_ground`.
- [ ] **Step 4: Verify after the Task 10 build** with `aapt2 dump badging <apk>` (Android SDK build-tools 36.0.0): `application-label:'Cinder'` and the icon entries are present.

### Task 10: Verify, visually check, build and serve

**Files:** Create `tool/render_screens_test.dart` (a throwaway renderer, not part of the suite).

- [ ] **Step 1: Run** `flutter analyze` → "No issues found"; `flutter test` → all PASS.
- [ ] **Step 2: Render and look.** `tool/render_screens_test.dart` loads both fonts with `FontLoader`, pumps start page, dock over a fake page, tab grid, menu sheet, wallpaper library and four welcome frames (0.3 s, 1.5 s, 2.3 s, 3.2 s) at 390x844 on Ember, Cinder Light and one gradient palette, and writes PNGs to the scratchpad via `RenderRepaintBoundary.toImage`. View every PNG with the Read tool; fix anything clipped, low-contrast or off-brand; repeat until clean. Delete the file afterwards.
- [ ] **Step 3: Build** `flutter build apk --release -P kotlin.incremental=false --dart-define=SUPABASE_URL=<from lib/utils/constants.dart> --dart-define=SUPABASE_ANON_KEY=<same>` (read the values with a script; do not print them). Expect `Built build\app\outputs\flutter-apk\app-release.apk`. Check size growth against the previous 53.8 MB (about 3 MB at most) and run the `aapt2` check from Task 9.
- [ ] **Step 4: Serve.** Copy the APK over `...\scratchpad\apk_share\CinderBrowser.apk`; confirm the Python server on port 8080 is still running (restart it if not); `curl -o` the file from `http://192.168.100.62:8080/CinderBrowser.apk` and compare the SHA-1 with the built file.
- [ ] **Step 5: Report** to the owner what was verified and what only a phone can show (animation smoothness, icon on the launcher, splash handover, photo loading on mobile data).
