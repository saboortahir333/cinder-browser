# Performance notes

How to measure, what was found, what was fixed.

## Measuring

* **UI frame cost, real window, AOT:**
  `flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart`
  drives the real app (typing in the address bar, submitting, opening tabs) and
  prints `PERF_REPORT` (build/raster per phase) and `LONGFRAME` lines for any
  frame over 50 ms. Judge by **build + raster**; the "total" span also includes
  waiting for vsync and looks worse than it is.
* **Live stats:** menu > Performance monitor (frame stats, page loads with
  shields on/off, memory). `CINDER_PERF_DUMP=<file>` makes any run write the
  same report to a file every 3 s.
* **Page loads:** compare a normal build with one built using
  `--dart-define=CINDER_NO_SHIELDS=true` (filtering compiled out).

## Findings (Windows 11, integrated GPU)

| Symptom | Cause | Fix |
|---|---|---|
| ~300 ms freeze about every second while the address bar caret blinked | The tab title used `TextOverflow.fade`; its shader layer made the GPU present call stall on each repaint (`FlutterCompositorPresentLayers` 300+ ms; found by bisecting the widget tree) | Ellipsis instead of fade |
| ~250 ms stall every ~10th frame on the new-tab page | A live `BackdropFilter` blur behind every tile (reproduced with 12 tiles) | Frosted look drawn with a translucent gradient, no backdrop blur |
| Selected-tab shadow | `canvas.drawShadow` on a concave path is slow when the raster cache rebuilds | Two flat offset copies |
| ~250 ms freeze the first time the menu or site panel opened | The Ash mascot was painted live: its many gradients make the GPU compile several shaders on first use (bisected: 247 ms with Ash, 50 ms without) | Ash is a pre-rendered image (`assets/brand/ash.png`); `tool/gen_ash_png.dart` redraws it from `AshPainter` |
| ~30 ms extra on the first tab switch after the pill redesign | Gradient underline plus an opacity layer on the selected tab | Solid colour tween, flat (unblurred) shadow |
| Startup | Filter lists (3.5 MB) and the malware host file were loaded and parsed before the first page could start | Built-in rules load first, filter attaches, big lists load in the background; host file parsed in an isolate |

Result (typing 25 keys in the address bar, profile build): worst frame
**338 ms -> 19 ms** (build ~0.3 ms, raster ~1.7 ms median). Opening tabs: worst
frame 88-168 ms -> about 26-60 ms. The only remaining long frame is the very
first one after launch (~300 ms, engine and first draw).

After the Firefox-style redesign (pill tabs, gradient themes, menu and site
panels), same benchmark: typing worst frame 6 ms, page loading 5 ms, opening
tabs 33 ms, **first** menu open 42 ms and first dismissal ~45 ms (one-time
first-use cost of the panel's layers; later opens are ~5 ms). No frame over
50 ms after startup. The benchmark also opens and dismisses the menu panel, the
home page's right-click menu and its Customize menu.

Rules that keep it this way: no `TextOverflow.fade`, no `BackdropFilter`, no
`drawShadow` on concave paths, no blurred shadows or opacity layers on things
that change when tabs change, and no live-painted artwork with many gradients
(ship it as an image).

## Not a problem (measured)

* Request filtering: median page loads with shields on vs compiled out are
  within network noise (about +10 ms on example.com, faster on ad-heavy pages).
* Address-bar suggestions: the history cache is 150 items; cost is negligible.
* A pre-compiled shader warm-up made no measurable difference and was removed.
