# The window's title bar

Cinder has no system title bar. The tab strip sits in that row, with the
minimize / maximize / close buttons at its right end, drawn in the browser's
theme: a gradient theme runs straight through the top of the window, the
buttons use the theme's text colour, and they dim when another window has the
focus. This is how Firefox and Chrome look on Windows, and it saves the height
the old title bar took.

## How it works

Windows still does the work that is hard to get right, so nothing here is
emulated and nothing can lag:

* `windows/runner/win32_window.cpp` answers `WM_NCCALCSIZE` so the client area
  starts at the top of the window (the side and bottom frame stay, they are the
  resize borders; a maximized window starts at the top of the screen). Windows
  asks in two forms (`wParam` TRUE with a params struct, FALSE with a bare
  rect; the second is used when a window is first shown) and both must be
  answered, otherwise the system title bar's space comes back until the next
  resize. The frame is also computed once right after the window is created,
  so the Flutter view starts at the right size.
* It answers `WM_NCHITTEST` for the regions Flutter drew: empty strip areas are
  `HTCAPTION`, the three buttons are `HTMINBUTTON` / `HTMAXBUTTON` / `HTCLOSE`,
  and the top 5 px are the top resize edge. That gives native dragging,
  double-click to maximize or restore, the system menu on right click, edge
  snapping, and the Windows 11 snap-layout flyout on the maximize button.
* The Flutter view covers the whole client area, so Windows asks *it* what is
  under the pointer. A subclass answers `HTTRANSPARENT` over those regions,
  which hands the question to the top-level window.
* Clicks on the buttons are completed natively (`WM_NCLBUTTONDOWN` /
  `WM_NCLBUTTONUP`, then the same `WM_SYSCOMMAND` the system menu sends). The
  runner reports hover / pressed / maximized / active to Dart over the
  `cinder/window` channel so the buttons can show them.

`lib/ui/chrome/window_chrome.dart` is the Dart half:

* `CaptionDragRegion` wraps an empty part of the strip and reports its
  position to the runner (only when it changes).
* `CaptionButtons` draws the buttons from the reported state. A tap that does
  reach Flutter (assistive technology) performs the same action.
* The tab strip always keeps a 32 px empty gap to the right of the tabs, so the
  window can be dragged however many tabs are open.

## Limits

* The buttons have no tooltips, like most browsers' caption buttons.
* An interactive widget must not be put inside a `CaptionDragRegion`: over it
  Windows, not Flutter, receives the mouse.
* Native pieces: `win32_window.cpp`, `flutter_window.cpp`; Dart:
  `window_chrome.dart`; tests: `test/window_chrome_test.dart` (Dart half). The
  hit testing was checked against the real window (see "Testing" below).

## Testing

`flutter test test/window_chrome_test.dart` covers the Dart half with a fake
runner. The native half is checked on the built app by asking Windows what is
under the pointer (`WM_NCHITTEST`) at points across the strip, then with real
mouse input: hover over every pair of regions (buttons, strip, tabs, page),
press and release on each button (a press that ends off the button does
nothing), dragging the empty strip, double-clicking it, resizing from the top
and side edges, and minimize / maximize / restore cycles in normal, private and
freshly launched windows. After each of these the client area must start 1 px
below the top of a normal window and at the top of the screen when maximized.

Pitfall when scripting this: pass negative coordinates to a PowerShell helper
as typed numbers, not bare literals (`-115` arrives as text and is not scaled).
