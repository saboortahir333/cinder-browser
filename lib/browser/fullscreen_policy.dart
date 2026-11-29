/// Full screen, the way Chrome and Firefox do it. There are two kinds and they
/// can overlap:
///
///  * **Browser full screen** (F11 or the menu): the window covers the whole
///    monitor and the tab strip and toolbar go away; pointing at the top edge
///    brings them back over the page until the pointer leaves.
///  * **Page full screen** (a video's full-screen button, a game, a slide
///    deck): the page asked for it. The window covers the monitor and all
///    browser UI stays hidden, with no way to reveal it, until the page (or
///    Esc) ends it.
///
/// The window is full screen while either is on, and a page ending its own
/// full screen must not end a full screen the user chose with F11.
enum FullscreenHint {
  none,

  /// Browser full screen: F11 leaves it.
  exitWithF11,

  /// Page full screen: Esc leaves it.
  exitWithEscape,
}

class FullscreenView {
  const FullscreenView({
    required this.windowFullscreen,
    required this.canRevealChrome,
    required this.hint,
  });

  static const FullscreenView off = FullscreenView(
    windowFullscreen: false,
    canRevealChrome: false,
    hint: FullscreenHint.none,
  );

  /// The window should cover its whole monitor (and the browser UI is hidden).
  final bool windowFullscreen;

  /// Pointing at the top edge may bring the tab strip and toolbar back.
  final bool canRevealChrome;

  /// What to tell the user when this state is entered.
  final FullscreenHint hint;

  /// The words for [hint], null for [FullscreenHint.none].
  String? get hintText => switch (hint) {
    FullscreenHint.none => null,
    FullscreenHint.exitWithF11 => 'Press F11 to exit full screen',
    FullscreenHint.exitWithEscape => 'Press Esc to exit full screen',
  };
}

FullscreenView decideFullscreen({
  required bool browserFullscreen,
  required bool pageFullscreen,
}) {
  if (pageFullscreen) {
    return const FullscreenView(
      windowFullscreen: true,
      canRevealChrome: false,
      hint: FullscreenHint.exitWithEscape,
    );
  }
  if (browserFullscreen) {
    return const FullscreenView(
      windowFullscreen: true,
      canRevealChrome: true,
      hint: FullscreenHint.exitWithF11,
    );
  }
  return FullscreenView.off;
}

/// Ends a page's own full screen (a no-op when it has none).
const String exitPageFullscreenScript =
    'if (document.fullscreenElement) { document.exitFullscreen(); }';

/// How long the revealed toolbar stays after the pointer leaves it.
const Duration kChromeHideDelay = Duration(milliseconds: 600);

/// How long the "press F11 / Esc to exit" note is shown.
const Duration kFullscreenHintDuration = Duration(milliseconds: 2800);

/// Whether the toolbar that was revealed over the page may slide away now.
/// It stays while the user is using it: typing in the address bar, choosing
/// from its suggestions, or with a menu or dialog open on top of it.
bool mayHideRevealedChrome({
  required bool addressFocused,
  required bool suggestionsOpen,
  required bool routeOnTop,
  required bool pointerOverChrome,
}) => !pointerOverChrome && !addressFocused && !suggestionsOpen && !routeOnTop;
