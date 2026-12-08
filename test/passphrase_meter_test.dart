import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/passphrase_meter.dart';

void main() {
  group('PassphraseMeter.read', () {
    test('nothing typed gives a tip and an empty bar', () {
      final r = PassphraseMeter.read('');
      expect(r.segments, 0);
      expect(r.label, 'Tip');
      expect(r.advice, contains('words'));
    });

    test('under 12 characters says how many more', () {
      expect(PassphraseMeter.read('a').advice, contains('11 more'));
      expect(PassphraseMeter.read('elevenchars').advice, contains('1 more'));
      expect(PassphraseMeter.read('short').label, 'Too short');
      expect(PassphraseMeter.read('short').segments, 1);
    });

    test('levels map to words and segments, rising with strength', () {
      final samples = <String, (String, int)>{
        'abcdefghijkl': ('Weak', 1),
        'correct horse battery': ('Fair', 2),
        'correct horse battery staple window': ('Good', 3),
        '9fK#2vQ!xL8mZp4@wR7&tY1^': ('Strong', 4),
      };
      samples.forEach((text, expected) {
        final r = PassphraseMeter.read(text);
        expect((r.label, r.segments), expected, reason: text);
      });
    });

    test('agrees with what is accepted: weak is exactly what is refused', () {
      // The meter must not call something fine that the form then refuses.
      for (final p in ['abcdefghijkl', 'passwordpassword', '123456789012']) {
        expect(PassphraseMeter.read(p).label, 'Weak', reason: p);
      }
      for (final p in ['correct horse battery staple', 'Tr0ub4dor&3x']) {
        expect(PassphraseMeter.read(p).label, isNot('Weak'), reason: p);
      }
    });

    test('never throws, even on huge or odd text', () {
      for (final p in ['x' * 100000, '🙂' * 50, '\u0000' * 20, ' ' * 30]) {
        expect(() => PassphraseMeter.read(p), returnsNormally);
      }
    });
  });

  group('PassphraseMeter widget', () {
    Widget host(
      TextEditingController c, {
      double width = 384,
      double textScale = 1,
      BrowserPalette palette = kPrivatePalette,
    }) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: PassphraseMeter(controller: c, palette: palette),
            ),
          ),
        ),
      ),
    );

    int filled(WidgetTester t, BrowserPalette p) {
      var n = 0;
      for (var i = 0; i < 4; i++) {
        final box = t.widget<Container>(find.byKey(ValueKey('meter-segment-$i')));
        final color = (box.decoration as BoxDecoration).color;
        if (color != p.soft) n++;
      }
      return n;
    }

    testWidgets('starts with the tip and an empty bar', (t) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await t.pumpWidget(host(c));
      expect(find.textContaining('Tip.', findRichText: true), findsOneWidget);
      expect(filled(t, kPrivatePalette), 0);
    });

    testWidgets('follows what is typed, live', (t) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await t.pumpWidget(host(c));

      c.text = 'abc';
      await t.pump();
      expect(find.textContaining('Too short', findRichText: true), findsOneWidget);
      expect(filled(t, kPrivatePalette), 1);

      c.text = 'correct horse battery';
      await t.pump();
      expect(find.textContaining('Fair.', findRichText: true), findsOneWidget);
      expect(filled(t, kPrivatePalette), 2);

      c.text = '9fK#2vQ!xL8mZp4@wR7&tY1^';
      await t.pump();
      expect(find.textContaining('Strong.', findRichText: true), findsOneWidget);
      expect(filled(t, kPrivatePalette), 4);

      c.clear();
      await t.pump();
      expect(filled(t, kPrivatePalette), 0);
    });

    testWidgets('the level is in words, not only colour, and is announced', (t) async {
      final handle = t.ensureSemantics();
      final c = TextEditingController(text: 'correct horse battery staple');
      addTearDown(c.dispose);
      await t.pumpWidget(host(c));
      expect(
        find.bySemanticsLabel(RegExp(r'^Passphrase strength: (Fair|Good)\.')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('does not overflow narrow, large or in any palette', (t) async {
      final c = TextEditingController(text: 'correct horse battery staple');
      addTearDown(c.dispose);
      for (final scale in [1.0, 1.6, 2.0]) {
        for (final width in [384.0, 300.0, 220.0]) {
          await t.pumpWidget(host(c, width: width, textScale: scale));
          expect(t.takeException(), isNull, reason: '$width wide at ${scale}x');
        }
      }
      for (final p in [kPrivatePalette, kHighContrastDarkPalette, kHighContrastLightPalette]) {
        await t.pumpWidget(host(c, palette: p));
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('stays responsive while a very long text is typed', (t) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await t.pumpWidget(host(c));
      final sw = Stopwatch()..start();
      c.text = 'word ' * 20000;
      await t.pump();
      expect(sw.elapsedMilliseconds, lessThan(3000));
      expect(t.takeException(), isNull);
    });
  });
}
