import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/browser/fullscreen_policy.dart';
import 'package:saboor_browser/ui/chrome/fullscreen_ui.dart';
import 'package:saboor_browser/ui/chrome/window_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decideFullscreen', () {
    test('nothing asked: a normal window', () {
      final v = decideFullscreen(
        browserFullscreen: false,
        pageFullscreen: false,
      );
      expect(v.windowFullscreen, isFalse);
      expect(v.canRevealChrome, isFalse);
      expect(v.hint, FullscreenHint.none);
      expect(v.hintText, isNull);
    });

    test('F11: the window is full screen and the toolbar can be revealed', () {
      final v = decideFullscreen(
        browserFullscreen: true,
        pageFullscreen: false,
      );
      expect(v.windowFullscreen, isTrue);
      expect(v.canRevealChrome, isTrue);
      expect(v.hint, FullscreenHint.exitWithF11);
      expect(v.hintText, contains('F11'));
    });

    test('a page in full screen hides everything, with no reveal', () {
      final v = decideFullscreen(
        browserFullscreen: false,
        pageFullscreen: true,
      );
      expect(v.windowFullscreen, isTrue);
      expect(v.canRevealChrome, isFalse);
      expect(v.hint, FullscreenHint.exitWithEscape);
      expect(v.hintText, contains('Esc'));
    });

    test('both: the page wins while it lasts, F11 full screen survives it', () {
      final both = decideFullscreen(
        browserFullscreen: true,
        pageFullscreen: true,
      );
      expect(both.windowFullscreen, isTrue);
      expect(both.canRevealChrome, isFalse);
      expect(both.hint, FullscreenHint.exitWithEscape);

      // The page ends its own full screen: the window stays full screen
      // because the user chose that with F11.
      final after = decideFullscreen(
        browserFullscreen: true,
        pageFullscreen: false,
      );
      expect(after.windowFullscreen, isTrue);
      expect(after.canRevealChrome, isTrue);
    });
  });

  group('mayHideRevealedChrome', () {
    bool may({
      bool addressFocused = false,
      bool suggestionsOpen = false,
      bool routeOnTop = false,
      bool pointerOverChrome = false,
    }) => mayHideRevealedChrome(
      addressFocused: addressFocused,
      suggestionsOpen: suggestionsOpen,
      routeOnTop: routeOnTop,
      pointerOverChrome: pointerOverChrome,
    );

    test('hides when nothing is using it', () => expect(may(), isTrue));

    test('stays while the pointer is on it', () {
      expect(may(pointerOverChrome: true), isFalse);
    });

    test('stays while the address bar is being used', () {
      expect(may(addressFocused: true), isFalse);
      expect(may(suggestionsOpen: true), isFalse);
    });

    test('stays while a menu or dialog is open over it', () {
      expect(may(routeOnTop: true), isFalse);
    });
  });

  test('exit script only acts when the page is full screen', () {
    expect(exitPageFullscreenScript, contains('document.fullscreenElement'));
    expect(exitPageFullscreenScript, contains('exitFullscreen'));
  });

  group('TopEdgeReveal', () {
    Widget host({required VoidCallback onReveal, required VoidCallback onTap}) {
      // Like the page under the top edge: a target that must keep working.
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: const ColoredBox(color: Colors.blueGrey),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: TopEdgeReveal(onReveal: onReveal),
            ),
          ],
        ),
      );
    }

    testWidgets('pointing at the top edge reveals', (tester) async {
      var reveals = 0;
      await tester.pumpWidget(host(onReveal: () => reveals++, onTap: () {}));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      await tester.pump();
      expect(reveals, 0);
      await mouse.moveTo(const Offset(300, 2));
      await tester.pump();
      expect(reveals, greaterThan(0));
    });

    testWidgets('lower down does not reveal', (tester) async {
      var reveals = 0;
      await tester.pumpWidget(host(onReveal: () => reveals++, onTap: () {}));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 20));
      await mouse.moveTo(const Offset(300, 40));
      await tester.pump();
      expect(reveals, 0);
    });

    testWidgets('the page under the edge still gets clicks', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(onReveal: () {}, onTap: () => taps++));
      await tester.tapAt(const Offset(300, 2));
      await tester.tapAt(const Offset(300, 200));
      expect(taps, 2);
    });
  });

  testWidgets('the hint note takes no clicks and is announced', (tester) async {
    var taps = 0;
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
            const Positioned.fill(
              child: FullscreenHintNote(text: 'Press F11 to exit full screen'),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Press F11 to exit full screen'), findsOneWidget);
    await tester.tapAt(const Offset(400, 50));
    expect(taps, 1);
    handle.dispose();
  });

  group('window channel', () {
    test('the window state carries full screen', () {
      expect(
        CaptionState.fromMap({'fullscreen': true}).fullscreen,
        isTrue,
      );
      expect(CaptionState.fromMap({'fullscreen': false}).fullscreen, isFalse);
      expect(CaptionState.fromMap(null).fullscreen, isFalse);
      expect(
        const CaptionState(fullscreen: true) == const CaptionState(),
        isFalse,
      );
    });

    test('setFullscreen sends the flag and applies the reply', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('cinder/window');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return {'fullscreen': call.arguments, 'maximized': false};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final chrome = WindowChrome.withChannel(channel);
      await chrome.setFullscreen(true);
      expect(calls.single.method, 'setFullscreen');
      expect(calls.single.arguments, true);
      expect(chrome.state.value.fullscreen, isTrue);
      await chrome.setFullscreen(false);
      expect(calls.last.arguments, false);
      expect(chrome.state.value.fullscreen, isFalse);
    });

    test('without a runner it is not an error', () async {
      final chrome = WindowChrome.withChannel(
        const MethodChannel('cinder/window-missing'),
      );
      await expectLater(chrome.setFullscreen(true), completes);
    });
  });
}
