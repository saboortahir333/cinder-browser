import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';

/// The window has no system title bar. The tab strip sits in that row and the
/// minimize / maximize / close buttons are drawn here in the browser's theme,
/// like Firefox and Chrome do, so the top of the window always matches the
/// theme (a gradient theme runs straight through it).
///
/// Windows still does the real work, so nothing here can lag or misbehave:
/// the runner (windows/runner/win32_window.cpp) reports the regions drawn here
/// to the OS as caption / maximize / minimize / close, which gives native
/// dragging, double-click to maximize, the system menu, edge snapping and the
/// Windows 11 snap-layout flyout. This file only
///   * tells the runner where those regions are ([WindowChrome.setRegion]),
///   * draws the buttons and their hover / pressed look from the state the
///     runner reports ([CaptionState]).

/// Size of one caption button (Windows 11 uses 46 x 32; the strip here is
/// taller, so the buttons are too).
const double kCaptionButtonWidth = 46;
const double kCaptionButtonHeight = 40;
const double kCaptionButtonsWidth = kCaptionButtonWidth * 3;

/// The numbering is shared with the runner (`CaptionButton` in win32_window.h).
enum CaptionButton { none, minimize, maximize, close }

@immutable
class CaptionState {
  const CaptionState({
    this.hover = CaptionButton.none,
    this.pressed = CaptionButton.none,
    this.maximized = false,
    this.active = true,
    this.fullscreen = false,
  });

  /// Reads the map the runner sends; anything malformed gives the default.
  factory CaptionState.fromMap(Object? raw) {
    if (raw is! Map) return const CaptionState();
    CaptionButton button(Object? v) {
      if (v is int && v >= 0 && v < CaptionButton.values.length) {
        return CaptionButton.values[v];
      }
      return CaptionButton.none;
    }

    return CaptionState(
      hover: button(raw['hover']),
      pressed: button(raw['pressed']),
      maximized: raw['maximized'] == true,
      active: raw['active'] != false,
      fullscreen: raw['fullscreen'] == true,
    );
  }

  final CaptionButton hover;

  /// Only set while the pointer is still on the pressed button.
  final CaptionButton pressed;
  final bool maximized;

  /// False while another window has the focus.
  final bool active;

  /// The window covers its whole monitor (F11 or a page's full screen).
  final bool fullscreen;

  @override
  bool operator ==(Object other) =>
      other is CaptionState &&
      other.hover == hover &&
      other.pressed == pressed &&
      other.maximized == maximized &&
      other.active == active &&
      other.fullscreen == fullscreen;

  @override
  int get hashCode =>
      Object.hash(hover, pressed, maximized, active, fullscreen);
}

class WindowChrome {
  WindowChrome.withChannel(this._channel) {
    _channel.setMethodCallHandler(_onNativeCall);
  }

  static final WindowChrome instance = WindowChrome.withChannel(
    const MethodChannel('cinder/window'),
  );

  final MethodChannel _channel;

  /// What the runner last reported about the buttons and the window.
  final ValueNotifier<CaptionState> state = ValueNotifier(
    const CaptionState(),
  );

  final Map<Object, Rect> _regions = {};
  // A count, not a flag: when the strip is rebuilt with a different shape (a
  // theme change) the new buttons mount before the old ones are disposed.
  int _buttonRefs = 0;
  bool get _buttonsShown => _buttonRefs > 0;
  bool _flushScheduled = false;
  List<Rect>? _sentRegions;
  bool _sentButtons = false;

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'captionState') {
      state.value = CaptionState.fromMap(call.arguments);
    }
    return null;
  }

  /// Registers (or with null removes) an empty strip area that drags the
  /// window. [rect] is in logical pixels relative to the window's content.
  void setRegion(Object owner, Rect? rect) {
    if (rect == null) {
      if (_regions.remove(owner) == null) return;
    } else {
      if (_regions[owner] == rect) return;
      _regions[owner] = rect;
    }
    _scheduleFlush();
  }

  /// Called by every mounted [CaptionButtons] and balanced by [buttonsGone].
  void buttonsShown() {
    _buttonRefs++;
    _scheduleFlush();
  }

  void buttonsGone() {
    if (_buttonRefs == 0) return;
    _buttonRefs--;
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      unawaited(_flush());
    });
  }

  static bool _sameRects(List<Rect>? a, List<Rect> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i].left - b[i].left).abs() > 0.01 ||
          (a[i].top - b[i].top).abs() > 0.01 ||
          (a[i].right - b[i].right).abs() > 0.01 ||
          (a[i].bottom - b[i].bottom).abs() > 0.01) {
        return false;
      }
    }
    return true;
  }

  Future<void> _flush() async {
    final rects = _regions.values.toList()
      ..sort((a, b) {
        final byTop = a.top.compareTo(b.top);
        return byTop != 0 ? byTop : a.left.compareTo(b.left);
      });
    if (_sameRects(_sentRegions, rects) && _sentButtons == _buttonsShown) {
      return;
    }
    _sentRegions = rects;
    _sentButtons = _buttonsShown;
    try {
      final reply = await _channel.invokeMethod<Object?>('setLayout', {
        'buttonsWidth': _buttonsShown ? kCaptionButtonsWidth : 0.0,
        'buttonsHeight': _buttonsShown ? kCaptionButtonHeight : 0.0,
        'dragRects': [
          for (final r in rects) [r.left, r.top, r.right, r.bottom],
        ],
      });
      if (reply != null) state.value = CaptionState.fromMap(reply);
    } on MissingPluginException {
      // No runner behind the channel (tests, other hosts): nothing to tell.
    } on PlatformException catch (error) {
      debugPrint('window layout rejected: ${error.code}');
    }
  }

  /// Makes the window cover its whole monitor, or puts it back the way it was
  /// (size, position and maximized state).
  Future<void> setFullscreen(bool on) async {
    try {
      final reply = await _channel.invokeMethod<Object?>('setFullscreen', on);
      if (reply != null) state.value = CaptionState.fromMap(reply);
    } on MissingPluginException {
      // No runner behind the channel (tests, other hosts).
    } on PlatformException catch (error) {
      debugPrint('fullscreen rejected: ${error.code}');
    }
  }

  /// Runs a caption action the way the system menu does. Windows normally
  /// handles clicks on the buttons itself; this covers input it does not
  /// route (and assistive technology).
  Future<void> perform(CaptionButton button) async {
    final method = switch (button) {
      CaptionButton.minimize => 'minimize',
      CaptionButton.maximize => 'toggleMaximize',
      CaptionButton.close => 'close',
      CaptionButton.none => null,
    };
    if (method == null) return;
    try {
      await _channel.invokeMethod<Object?>(method);
    } on MissingPluginException {
      // Nothing to act on.
    } on PlatformException catch (error) {
      debugPrint('window action rejected: ${error.code}');
    }
  }
}

/// An empty part of the tab strip that drags the window (like the gaps beside
/// the tabs in Firefox). The child must not be interactive: over this area
/// Windows, not Flutter, receives the mouse.
class CaptionDragRegion extends SingleChildRenderObjectWidget {
  const CaptionDragRegion({super.key, super.child, this.chrome});

  final WindowChrome? chrome;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCaptionDragRegion(chrome ?? WindowChrome.instance);

  @override
  void updateRenderObject(BuildContext context, RenderProxyBox renderObject) {
    (renderObject as _RenderCaptionDragRegion).chrome =
        chrome ?? WindowChrome.instance;
  }
}

class _RenderCaptionDragRegion extends RenderProxyBox {
  _RenderCaptionDragRegion(this._chrome);

  WindowChrome _chrome;
  set chrome(WindowChrome value) {
    if (identical(_chrome, value)) return;
    _chrome.setRegion(this, null);
    _chrome = value;
    markNeedsPaint();
  }

  // Reported from paint: it runs whenever the area changed size or position.
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (attached && hasSize) {
      _chrome.setRegion(this, localToGlobal(Offset.zero) & size);
    }
  }

  @override
  void detach() {
    _chrome.setRegion(this, null);
    super.detach();
  }
}

/// Minimize, maximize / restore and close, drawn in the browser theme.
class CaptionButtons extends StatefulWidget {
  const CaptionButtons({super.key, required this.palette, this.chrome});

  final BrowserPalette palette;
  final WindowChrome? chrome;

  @override
  State<CaptionButtons> createState() => _CaptionButtonsState();
}

class _CaptionButtonsState extends State<CaptionButtons> {
  WindowChrome get _chrome => widget.chrome ?? WindowChrome.instance;

  @override
  void initState() {
    super.initState();
    _chrome.buttonsShown();
  }

  @override
  void dispose() {
    _chrome.buttonsGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ValueListenableBuilder<CaptionState>(
      valueListenable: _chrome.state,
      builder: (context, state, _) => SizedBox(
        width: kCaptionButtonsWidth,
        height: kCaptionButtonHeight,
        child: Row(
          children: [
            _button(CaptionButton.minimize, 'Minimize', state, dpr),
            _button(
              CaptionButton.maximize,
              state.maximized ? 'Restore' : 'Maximize',
              state,
              dpr,
            ),
            _button(CaptionButton.close, 'Close', state, dpr),
          ],
        ),
      ),
    );
  }

  Widget _button(
    CaptionButton kind,
    String label,
    CaptionState state,
    double dpr,
  ) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: () => unawaited(_chrome.perform(kind)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_chrome.perform(kind)),
        child: CustomPaint(
          size: const Size(kCaptionButtonWidth, kCaptionButtonHeight),
          painter: CaptionButtonPainter(
            kind: kind,
            palette: widget.palette,
            hovered: state.hover == kind,
            pressed: state.pressed == kind,
            maximized: state.maximized,
            active: state.active,
            devicePixelRatio: dpr,
          ),
        ),
      ),
    );
  }
}

/// Windows' own close-button red.
const Color kCaptionCloseHover = Color(0xFFC42B1C);
const Color kCaptionClosePressed = Color(0xFFB02417);

@visibleForTesting
class CaptionButtonPainter extends CustomPainter {
  const CaptionButtonPainter({
    required this.kind,
    required this.palette,
    required this.hovered,
    required this.pressed,
    required this.maximized,
    required this.active,
    required this.devicePixelRatio,
  });

  final CaptionButton kind;
  final BrowserPalette palette;
  final bool hovered;
  final bool pressed;
  final bool maximized;
  final bool active;
  final double devicePixelRatio;

  bool get _onRed => kind == CaptionButton.close && (hovered || pressed);

  /// The fill behind the glyph, null when the button is at rest.
  Color? get background {
    if (kind == CaptionButton.close) {
      if (pressed) return kCaptionClosePressed;
      if (hovered) return kCaptionCloseHover;
      return null;
    }
    if (pressed) return palette.pressed;
    if (hovered) return palette.hover;
    return null;
  }

  Color get glyph {
    if (_onRed) return Colors.white;
    return active ? palette.ink : palette.ink.withValues(alpha: 0.55);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = background;
    if (fill != null) {
      canvas.drawRect(Offset.zero & size, Paint()..color = fill);
    }

    final dpr = devicePixelRatio;
    // One device pixel wide lines, centred on pixel centres so they are crisp.
    final hairline = 1 / dpr;
    double snap(double v) => (v * dpr).floorToDouble() / dpr + hairline / 2;
    final cx = snap(size.width / 2);
    final cy = snap(size.height / 2);
    const half = 5.0;
    final line = Paint()
      ..color = glyph
      ..style = PaintingStyle.stroke
      ..strokeWidth = hairline;

    switch (kind) {
      case CaptionButton.minimize:
        canvas.drawLine(Offset(cx - half, cy), Offset(cx + half, cy), line);
      case CaptionButton.maximize:
        if (maximized) {
          // Restore: a square in front, the corner of one behind it.
          final front = RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - half, cy - half + 2, 8, 8),
            const Radius.circular(1),
          );
          canvas.drawRRect(front, line);
          final back = Path()
            ..moveTo(cx - half + 2, cy - half + 2)
            ..lineTo(cx - half + 2, cy - half)
            ..lineTo(cx + half, cy - half)
            ..lineTo(cx + half, cy + half - 2)
            ..lineTo(cx + half - 2, cy + half - 2);
          canvas.drawPath(back, line);
        } else {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(cx - half, cy - half, half * 2, half * 2),
              const Radius.circular(1.5),
            ),
            line,
          );
        }
      case CaptionButton.close:
        final cross = Paint()
          ..color = glyph
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.butt
          ..isAntiAlias = true
          ..strokeWidth = 1;
        canvas.drawLine(
          Offset(cx - half, cy - half),
          Offset(cx + half, cy + half),
          cross,
        );
        canvas.drawLine(
          Offset(cx + half, cy - half),
          Offset(cx - half, cy + half),
          cross,
        );
      case CaptionButton.none:
        break;
    }
  }

  @override
  bool shouldRepaint(CaptionButtonPainter old) =>
      old.kind != kind ||
      old.palette != palette ||
      old.hovered != hovered ||
      old.pressed != pressed ||
      old.maximized != maximized ||
      old.active != active ||
      old.devicePixelRatio != devicePixelRatio;
}
