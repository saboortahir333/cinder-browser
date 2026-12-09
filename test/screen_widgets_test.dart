import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/screen_widgets.dart';

BrowserPalette get _p => kPalettes.first;

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: Center(child: SizedBox(width: 600, child: child))),
  ),
);

void main() {
  group('ScreenHeader', () {
    testWidgets('shows title, subtitle and calls onClose', (tester) async {
      var closed = 0;
      await tester.pumpWidget(
        _app(
          ScreenHeader(
            palette: _p,
            icon: Icons.history_rounded,
            title: 'History',
            subtitle: 'Pages you visited.',
            onClose: () => closed++,
          ),
        ),
      );
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Pages you visited.'), findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      expect(closed, 1);
    });

    testWidgets('shows its actions before the close button', (tester) async {
      await tester.pumpWidget(
        _app(
          ScreenHeader(
            palette: _p,
            icon: Icons.history_rounded,
            title: 'History',
            subtitle: 's',
            actions: [TextButton(onPressed: () {}, child: const Text('Clear History'))],
            onClose: () {},
          ),
        ),
      );
      expect(find.text('Clear History'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Clear History')).dx,
        lessThan(tester.getTopLeft(find.byTooltip('Close')).dx),
      );
    });

    testWidgets('a long title and subtitle at text scale 1.5 do not overflow', (tester) async {
      await tester.pumpWidget(
        _app(
          ScreenHeader(
            palette: _p,
            icon: Icons.history_rounded,
            title: 'T' * 200,
            subtitle: 'S' * 400,
            onClose: () {},
          ),
          textScale: 1.5,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('ScreenFrame', () {
    testWidgets('draws no BackdropFilter', (tester) async {
      await tester.pumpWidget(
        _app(ScreenFrame(palette: _p, child: const SizedBox(height: 40, child: Text('body')))),
      );
      expect(find.text('body'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('stays solid on a high-contrast palette', (tester) async {
      final hc = kPalettes.firstWhere((p) => p.id.startsWith('high-contrast'));
      await tester.pumpWidget(
        _app(ScreenFrame(palette: hc, child: const SizedBox(height: 40))),
      );
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(ScreenFrame), matching: find.byType(DecoratedBox)).first,
      );
      final gradient = (box.decoration as BoxDecoration).gradient! as LinearGradient;
      for (final c in gradient.colors) {
        expect(c.a, 1.0);
      }
    });

    testWidgets('respects its maximum size', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ScreenFrame(
                palette: _p,
                maxWidth: 300,
                maxHeight: 200,
                child: const SizedBox(width: 900, height: 900),
              ),
            ),
          ),
        ),
      );
      final size = tester.getSize(find.byType(ScreenFrame));
      expect(size.width, lessThanOrEqualTo(300));
      expect(size.height, lessThanOrEqualTo(200));
    });
  });

  group('ScreenListRow', () {
    ScreenListRow row({VoidCallback? onTap, String? title, Widget? trailing}) => ScreenListRow(
      palette: _p,
      leading: const Icon(Icons.language),
      title: title ?? 'Example',
      subtitle: 'https://example.com',
      trailing: trailing,
      onTap: onTap ?? () {},
    );

    Color rowColor(WidgetTester tester) {
      final box = tester.widget<AnimatedContainer>(
        find.descendant(of: find.byType(ScreenListRow), matching: find.byType(AnimatedContainer)),
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    testWidgets('calls onTap and shows a hover tint', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_app(row(onTap: () => taps++)));
      expect(rowColor(tester).a, 0, reason: 'no tint at rest');

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Example')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(rowColor(tester).a, greaterThan(0), reason: 'tinted under the pointer');

      await tester.tap(find.text('Example'));
      expect(taps, 1);
    });

    testWidgets('a trailing button works on its own and does not trigger onTap', (tester) async {
      var taps = 0;
      var removed = 0;
      await tester.pumpWidget(
        _app(
          row(
            onTap: () => taps++,
            trailing: IconButton(
              tooltip: 'Remove',
              onPressed: () => removed++,
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Remove'));
      expect(removed, 1);
      expect(taps, 0);
    });

    testWidgets('ellipsizes a very long title at text scale 1.5', (tester) async {
      await tester.pumpWidget(_app(row(title: 'W' * 300), textScale: 1.5));
      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(find.text('W' * 300));
      expect(title.overflow, TextOverflow.ellipsis);
      expect(title.maxLines, 1);
    });

    testWidgets('is spoken as one button with its title and subtitle', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(row()));
      expect(find.bySemanticsLabel('Example, https://example.com'), findsOneWidget);
      handle.dispose();
    });
  });
}
