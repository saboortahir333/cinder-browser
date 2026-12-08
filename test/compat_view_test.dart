import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/rendering/compat_mode.dart';
import 'package:saboor_browser/rendering/compat_page_view.dart';

import 'support/fake_cdp.dart';

/// A 1x1 PNG, standing in for a screencast frame.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

Widget _app(
  Future<CdpTransport?> Function() transport, {
  List<bool>? engaged,
}) => MaterialApp(
  home: Scaffold(
    body: CompatPageView(
      transport: transport,
      background: Colors.black,
      foreground: Colors.white,
      onEngaged: engaged?.add,
    ),
  ),
);

/// The tab's connection, as the shell hands it out.
Future<CdpTransport?> Function() _always(FakeCdp fake) =>
    () async => fake;

/// Lets the fake's futures, the post-frame start and any timers run.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void _bigWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  group('CompatPageView', () {
    testWidgets('streams frames from the tab itself into the view', (
      tester,
    ) async {
      _bigWindow(tester);
      final fake = FakeCdp();
      final engaged = <bool>[];
      await tester.pumpWidget(_app(_always(fake), engaged: engaged));
      expect(find.text('Starting compatibility view…'), findsOneWidget);
      await _settle(tester);

      final start = fake.of('Page.startScreencast').single;
      expect(start.params!['maxWidth'], 1000);
      expect(start.params!['maxHeight'], 500);
      expect(start.session, isNull, reason: 'the page itself, no child session');
      expect(engaged, [true]);
      expect(find.text('Getting the first frame…'), findsOneWidget);

      // The engine pushes a frame: it is decoded, shown, and acknowledged.
      fake.emit('Page.screencastFrame', {
        'data': _png,
        'sessionId': 7,
        'metadata': {'deviceWidth': 500, 'deviceHeight': 250},
      });
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);
      expect(fake.of('Page.screencastFrameAck').single.params!['sessionId'], 7);

      await _unmount(tester);
      expect(engaged, [true, false]);
      expect(fake.of('Page.stopScreencast'), hasLength(1));
    });

    testWidgets('never looks tabs up or runs script in the page', (tester) async {
      _bigWindow(tester);
      final fake = FakeCdp();
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);
      await _unmount(tester);
      const used = {
        'Page.startScreencast',
        'Page.getLayoutMetrics',
        'Page.stopScreencast',
      };
      expect(fake.calls.map((c) => c.method).toSet().difference(used), isEmpty);
    });

    testWidgets('a frame from some other session is not drawn or acknowledged', (
      tester,
    ) async {
      _bigWindow(tester);
      final fake = FakeCdp();
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);
      fake.emit('Page.screencastFrame', {
        'data': _png,
        'sessionId': 9,
      }, session: 'child');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      expect(find.byType(RawImage), findsNothing);
      expect(fake.of('Page.screencastFrameAck'), isEmpty);
      await _unmount(tester);
    });

    testWidgets('a click lands at the right page position (page zoom)', (
      tester,
    ) async {
      _bigWindow(tester);
      final fake = FakeCdp();
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);

      // The page's CSS viewport is 500x250 but the view is 1000x500 logical
      // px (a 200% page zoom): a click at (200, 100) is CSS (100, 50).
      await tester.tapAt(const Offset(200, 100));
      await tester.pump();

      final press = fake
          .of('Input.dispatchMouseEvent')
          .firstWhere((c) => c.params!['type'] == 'mousePressed');
      expect(press.params!['x'], closeTo(100, 0.01));
      expect(press.params!['y'], closeTo(50, 0.01));
      expect(press.params!['button'], 'left');
      expect(press.params!['clickCount'], 1);
      expect(press.session, isNull);
      expect(
        fake
            .of('Input.dispatchMouseEvent')
            .any((c) => c.params!['type'] == 'mouseReleased'),
        isTrue,
      );
      await _unmount(tester);
    });

    testWidgets('the wheel scrolls the page, scaled to page pixels', (
      tester,
    ) async {
      _bigWindow(tester);
      final fake = FakeCdp();
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);

      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(const Offset(200, 200)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));

      final wheel = fake
          .of('Input.dispatchMouseEvent')
          .firstWhere((c) => c.params!['type'] == 'mouseWheel');
      expect(wheel.params!['x'], closeTo(100, 0.01));
      expect(wheel.params!['y'], closeTo(100, 0.01));
      expect(wheel.params!['deltaY'], closeTo(50, 0.01));
      await _unmount(tester);
    });

    testWidgets('typing reaches the page; Ctrl+V pastes the clipboard', (
      tester,
    ) async {
      _bigWindow(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': 'pasted text'} : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final fake = FakeCdp();
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);

      await tester.tapAt(const Offset(200, 100)); // focuses the view
      await tester.pump();

      await simulateKeyDownEvent(LogicalKeyboardKey.keyA, character: 'a');
      await simulateKeyUpEvent(LogicalKeyboardKey.keyA);
      final keys = fake.of('Input.dispatchKeyEvent').toList();
      expect(keys.first.params!['type'], 'keyDown');
      expect(keys.first.params!['text'], 'a');
      expect(keys.last.params!['type'], 'keyUp');

      // An app shortcut (Ctrl+T) is not swallowed by the page view.
      final before = fake.of('Input.dispatchKeyEvent').length;
      await simulateKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await simulateKeyDownEvent(LogicalKeyboardKey.keyT);
      await simulateKeyUpEvent(LogicalKeyboardKey.keyT);
      expect(fake.of('Input.dispatchKeyEvent').length, before);

      // Ctrl+V inserts the clipboard text.
      await simulateKeyDownEvent(LogicalKeyboardKey.keyV);
      await tester.pump();
      await simulateKeyUpEvent(LogicalKeyboardKey.keyV);
      await simulateKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(fake.of('Input.insertText').single.params!['text'], 'pasted text');
      await _unmount(tester);
    });

    testWidgets('says so, and can retry, when the engine refuses the stream', (
      tester,
    ) async {
      _bigWindow(tester);
      final fake = FakeCdp()..failures.add('Page.startScreencast');
      await tester.pumpWidget(_app(_always(fake)));
      await _settle(tester);

      expect(
        find.textContaining("Compatibility view couldn't start"),
        findsOneWidget,
      );

      fake.failures.clear();
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(fake.of('Page.startScreencast'), hasLength(2)); // refused, then ok
      expect(find.text('Getting the first frame…'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('says so when the tab has no engine connection', (tester) async {
      _bigWindow(tester);
      await tester.pumpWidget(_app(() async => null));
      await _settle(tester);
      expect(find.textContaining('Could not reach'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('re-attaches over a fresh connection when the old one is lost', (
      tester,
    ) async {
      _bigWindow(tester);
      final first = FakeCdp();
      final second = FakeCdp();
      final queue = [first, second];
      var asked = 0;
      await tester.pumpWidget(
        _app(() async => queue[asked < queue.length ? asked++ : 1]),
      );
      await _settle(tester);
      expect(first.of('Page.startScreencast'), hasLength(1));

      await first.close(); // the webview went away or was re-created
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await _settle(tester);
      expect(second.of('Page.startScreencast'), hasLength(1));
      await _unmount(tester);
    });
  });

  group('compat mode decision', () {
    bool decide(
      CompatPreference p, {
      bool remote = false,
      bool soft = false,
      bool attach = true,
    }) => shouldUseCompat(
      p,
      remoteSession: remote,
      softwareGpu: soft,
      canAttach: attach,
    );

    test('auto turns on only where capture is known to fail', () {
      expect(decide(CompatPreference.auto), isFalse);
      expect(decide(CompatPreference.auto, remote: true), isTrue);
      expect(decide(CompatPreference.auto, soft: true), isTrue);
    });

    test('the user preference overrides detection', () {
      expect(decide(CompatPreference.on), isTrue);
      expect(decide(CompatPreference.off, remote: true, soft: true), isFalse);
    });

    test('without a way to reach the engine it can never be used', () {
      expect(decide(CompatPreference.on, attach: false), isFalse);
      expect(
        decide(CompatPreference.auto, remote: true, attach: false),
        isFalse,
      );
    });

    test('parses and stores the preference', () {
      expect(CompatPreference.parse(null), CompatPreference.auto);
      expect(CompatPreference.parse('garbage'), CompatPreference.auto);
      expect(CompatPreference.parse('on'), CompatPreference.on);
      expect(CompatPreference.parse('off'), CompatPreference.off);
      for (final p in CompatPreference.values) {
        expect(CompatPreference.parse(p.storageValue), p);
      }
    });

    test('detects the forced software-rendering switch', () {
      expect(softwareRenderingRequested({'CINDER_DISABLE_GPU': '1'}), isTrue);
      expect(softwareRenderingRequested({'CINDER_DISABLE_GPU': '0'}), isFalse);
      expect(softwareRenderingRequested(const {}), isFalse);
    });

    test('remote-session detection runs against the real Win32 API', () {
      // True inside Remote Desktop, false on a local console; either way it
      // must answer without throwing.
      expect(isRemoteSession(), isA<bool>());
    });
  });
}
