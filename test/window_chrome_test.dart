import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/window_chrome.dart';

/// A stand-in for the runner: records what Dart sends over `cinder/window` and
/// can push button state back, like win32_window.cpp does.
class _FakeRunner {
  _FakeRunner(this.messenger) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'setLayout') {
        return {
          'hover': 0,
          'pressed': 0,
          'maximized': startMaximized,
          'active': true,
        };
      }
      return null;
    });
  }

  static const channel = MethodChannel('cinder/window');
  final TestDefaultBinaryMessenger messenger;
  final List<MethodCall> calls = [];
  bool startMaximized = false;

  List<MethodCall> get layouts =>
      calls.where((c) => c.method == 'setLayout').toList();

  Future<void> push(Map<String, Object?> state) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('captionState', state),
      ),
      (_) {},
    );
  }

  void dispose() => messenger.setMockMethodCallHandler(channel, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeRunner runner;
  late WindowChrome chrome;

  setUp(() {
    runner = _FakeRunner(
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger,
    );
    chrome = WindowChrome.withChannel(_FakeRunner.channel);
  });

  tearDown(() => runner.dispose());

  group('CaptionState.fromMap', () {
    test('reads what the runner sends', () {
      final s = CaptionState.fromMap({
        'hover': 3,
        'pressed': 2,
        'maximized': true,
        'active': false,
      });
      expect(s.hover, CaptionButton.close);
      expect(s.pressed, CaptionButton.maximize);
      expect(s.maximized, isTrue);
      expect(s.active, isFalse);
    });

    test('anything malformed falls back to the resting state', () {
      for (final raw in [null, 5, 'x', <Object?, Object?>{}, <int>[]]) {
        expect(CaptionState.fromMap(raw), const CaptionState(), reason: '$raw');
      }
      final s = CaptionState.fromMap({'hover': 99, 'pressed': -1});
      expect(s.hover, CaptionButton.none);
      expect(s.pressed, CaptionButton.none);
    });

    test('the numbering matches the runner (win32_window.h)', () {
      expect(CaptionButton.none.index, 0);
      expect(CaptionButton.minimize.index, 1);
      expect(CaptionButton.maximize.index, 2);
      expect(CaptionButton.close.index, 3);
    });
  });

  group('WindowChrome layout', () {
    test('sends the regions once and only again when they change', () async {
      chrome.buttonsShown();
      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 40, 48));
      await Future<void>.delayed(Duration.zero);
      expect(runner.layouts, hasLength(1));
      final args = runner.layouts.single.arguments as Map;
      expect(args['buttonsWidth'], kCaptionButtonsWidth);
      expect(args['buttonsHeight'], kCaptionButtonHeight);
      expect(args['dragRects'], [
        [0.0, 0.0, 40.0, 48.0],
      ]);

      // The same rectangle again, even from a repaint, sends nothing.
      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 40, 48));
      await Future<void>.delayed(Duration.zero);
      expect(runner.layouts, hasLength(1));

      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 60, 48));
      await Future<void>.delayed(Duration.zero);
      expect(runner.layouts, hasLength(2));

      chrome.setRegion('a', null);
      await Future<void>.delayed(Duration.zero);
      expect(runner.layouts, hasLength(3));
      expect((runner.layouts.last.arguments as Map)['dragRects'], isEmpty);
    });

    test('several changes in one frame are one message', () async {
      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 10, 10));
      chrome.setRegion('b', const Rect.fromLTWH(20, 0, 10, 10));
      chrome.setRegion('c', const Rect.fromLTWH(40, 0, 10, 10));
      await Future<void>.delayed(Duration.zero);
      expect(runner.layouts, hasLength(1));
      expect((runner.layouts.single.arguments as Map)['dragRects'], hasLength(3));
    });

    test('without buttons the runner is told there are none', () async {
      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 10, 10));
      await Future<void>.delayed(Duration.zero);
      final args = runner.layouts.single.arguments as Map;
      expect(args['buttonsWidth'], 0.0);
      expect(args['buttonsHeight'], 0.0);
    });

    test('the reply to setLayout carries the current window state', () async {
      runner.startMaximized = true;
      chrome.buttonsShown();
      await Future<void>.delayed(Duration.zero);
      expect(chrome.state.value.maximized, isTrue);
    });

    test('a runner that is not there is not an error', () async {
      runner.dispose();
      chrome.buttonsShown();
      chrome.setRegion('a', const Rect.fromLTWH(0, 0, 10, 10));
      await Future<void>.delayed(Duration.zero);
      await expectLater(chrome.perform(CaptionButton.close), completes);
    });

    test('state pushed by the runner reaches the listeners', () async {
      var notified = 0;
      chrome.state.addListener(() => notified++);
      await runner.push({'hover': 2, 'pressed': 0, 'maximized': false});
      expect(chrome.state.value.hover, CaptionButton.maximize);
      await runner.push({'hover': 2, 'pressed': 2, 'maximized': true});
      expect(chrome.state.value.pressed, CaptionButton.maximize);
      expect(chrome.state.value.maximized, isTrue);
      expect(notified, 2);
    });
  });

  group('widgets', () {
    Widget host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: child),
      ),
    );

    testWidgets('a drag region reports where it is and removes itself', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Padding(
            padding: const EdgeInsets.only(left: 30, top: 6),
            child: CaptionDragRegion(
              chrome: chrome,
              child: const SizedBox(width: 120, height: 36),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(runner.layouts, hasLength(1));
      expect((runner.layouts.single.arguments as Map)['dragRects'], [
        [30.0, 6.0, 150.0, 42.0],
      ]);

      await tester.pumpWidget(host(const SizedBox()));
      await tester.pump();
      expect(runner.layouts, hasLength(2));
      expect((runner.layouts.last.arguments as Map)['dragRects'], isEmpty);
    });

    testWidgets('the buttons register their size and say what they are', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(CaptionButtons(palette: kPalettes.first, chrome: chrome)),
      );
      await tester.pump();
      final args = runner.layouts.single.arguments as Map;
      expect(args['buttonsWidth'], 138.0);
      expect(args['buttonsHeight'], 40.0);
      expect(find.bySemanticsLabel('Minimize'), findsOneWidget);
      expect(find.bySemanticsLabel('Maximize'), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the middle button becomes Restore while maximized', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(CaptionButtons(palette: kPalettes.first, chrome: chrome)),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('Restore'), findsNothing);
      await runner.push({'maximized': true});
      await tester.pump();
      expect(find.bySemanticsLabel('Restore'), findsOneWidget);
      expect(find.bySemanticsLabel('Maximize'), findsNothing);
    });

    testWidgets('a tap that reaches Flutter still performs the action', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(CaptionButtons(palette: kPalettes.first, chrome: chrome)),
      );
      await tester.pump();
      await tester.tapAt(const Offset(kCaptionButtonWidth * 2.5, 20));
      await tester.tapAt(const Offset(kCaptionButtonWidth * 1.5, 20));
      await tester.tapAt(const Offset(kCaptionButtonWidth * 0.5, 20));
      expect(
        runner.calls.map((c) => c.method).where((m) => m != 'setLayout'),
        ['close', 'toggleMaximize', 'minimize'],
      );
    });

    testWidgets('rebuilding the strip in a new shape keeps the buttons', (
      tester,
    ) async {
      // A theme change wraps the header in a different widget: the new
      // buttons mount before the old ones are disposed. The runner must still
      // end up knowing the buttons exist (this once left it with none, so the
      // real buttons could not be hovered or clicked).
      final buttons = CaptionButtons(palette: kPalettes.first, chrome: chrome);
      await tester.pumpWidget(host(buttons));
      await tester.pump();
      await tester.pumpWidget(
        host(
          DecoratedBox(
            decoration: const BoxDecoration(color: Colors.black),
            child: CaptionButtons(palette: kPalettes.first, chrome: chrome),
          ),
        ),
      );
      await tester.pump();
      final last = runner.layouts.last.arguments as Map;
      expect(last['buttonsWidth'], 138.0);
      expect(last['buttonsHeight'], 40.0);
    });

    testWidgets('removing the buttons tells the runner there are none', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(CaptionButtons(palette: kPalettes.first, chrome: chrome)),
      );
      await tester.pump();
      await tester.pumpWidget(host(const SizedBox()));
      await tester.pump();
      expect((runner.layouts.last.arguments as Map)['buttonsWidth'], 0.0);
    });
  });

  group('CaptionButtonPainter', () {
    CaptionButtonPainter painter(
      CaptionButton kind, {
      BrowserPalette? palette,
      bool hovered = false,
      bool pressed = false,
      bool active = true,
    }) => CaptionButtonPainter(
      kind: kind,
      palette: palette ?? kPalettes.first,
      hovered: hovered,
      pressed: pressed,
      maximized: false,
      active: active,
      devicePixelRatio: 1,
    );

    test('close turns Windows red with a white glyph', () {
      final rest = painter(CaptionButton.close);
      expect(rest.background, isNull);
      final hover = painter(CaptionButton.close, hovered: true);
      expect(hover.background, kCaptionCloseHover);
      expect(hover.glyph, Colors.white);
      expect(
        painter(CaptionButton.close, pressed: true).background,
        kCaptionClosePressed,
      );
    });

    test('the other buttons use the theme hover and press tints', () {
      for (final palette in kPalettes) {
        final hover = painter(
          CaptionButton.minimize,
          palette: palette,
          hovered: true,
        );
        expect(hover.background, isNotNull, reason: palette.id);
        expect(hover.glyph, palette.ink, reason: palette.id);
        expect(
          painter(
            CaptionButton.maximize,
            palette: palette,
            pressed: true,
          ).background,
          isNot(hover.background),
          reason: palette.id,
        );
      }
    });

    test('glyphs follow the theme text colour and dim when inactive', () {
      for (final palette in kPalettes) {
        final active = painter(CaptionButton.minimize, palette: palette);
        expect(active.glyph, palette.ink, reason: palette.id);
        final inactive = painter(
          CaptionButton.minimize,
          palette: palette,
          active: false,
        );
        expect(inactive.glyph.a, lessThan(active.glyph.a), reason: palette.id);
      }
    });

    test('every button draws without error at every scale', () {
      for (final dpr in [1.0, 1.25, 1.5, 2.0, 3.0]) {
        for (final kind in [
          CaptionButton.minimize,
          CaptionButton.maximize,
          CaptionButton.close,
        ]) {
          for (final maximized in [false, true]) {
            final recorder = PictureRecorder();
            CaptionButtonPainter(
              kind: kind,
              palette: kPalettes[1],
              hovered: true,
              pressed: false,
              maximized: maximized,
              active: true,
              devicePixelRatio: dpr,
            ).paint(
              Canvas(recorder),
              const Size(kCaptionButtonWidth, kCaptionButtonHeight),
            );
            recorder.endRecording().dispose();
          }
        }
      }
    });
  });
}
