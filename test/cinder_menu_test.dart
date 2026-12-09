import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/cinder_menu.dart';
import 'package:saboor_browser/ui/chrome/panels.dart';

BrowserPalette get _p => kPalettes.first;

Widget _app(Widget Function(BuildContext) body, {Size size = const Size(1000, 700), bool reduce = false}) {
  return MediaQuery(
    data: MediaQueryData(size: size, disableAnimations: reduce),
    child: MaterialApp(home: Scaffold(body: Builder(builder: body))),
  );
}

const _abc = <CinderMenuEntry<String>>[
  CinderMenuItem(value: 'a', label: 'Item A'),
  CinderMenuItem(value: 'b', label: 'Item B'),
  CinderMenuItem(value: 'c', label: 'Item C'),
];

/// A button that opens [open] and stores what the menu returns.
Widget _opener(Future<String?> Function(BuildContext) open, void Function(String?) onResult) =>
    _app((ctx) => Center(
          child: TextButton(
            onPressed: () async => onResult(await open(ctx)),
            child: const Text('open'),
          ),
        ));

Future<void> _tapOpen(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens under an anchor and returns the picked value', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(100, 40, 30, 30), entries: _abc),
      (v) => result = v,
    ));
    await _tapOpen(tester);
    expect(find.text('Item A'), findsOneWidget);
    expect(find.text('Item B'), findsOneWidget);
    final box = tester.getRect(find.byType(PanelSurface));
    expect(box.left, 100);
    expect(box.top, closeTo(76, 0.5)); // anchor bottom (70) + 6
    await tester.tap(find.text('Item B'));
    await tester.pumpAndSettle();
    expect(result, 'b');
    expect(find.byType(PanelSurface), findsNothing);
  });

  testWidgets('opens at a point and stays inside the window', (tester) async {
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, at: const Offset(990, 690), entries: _abc),
      (_) {},
    ));
    await _tapOpen(tester);
    final r = tester.getRect(find.byType(PanelSurface));
    expect(const Rect.fromLTWH(0, 0, 1000, 700).contains(r.topLeft), isTrue);
    expect(r.right, lessThanOrEqualTo(1000));
    expect(r.bottom, lessThanOrEqualTo(700));
  });

  testWidgets('stays on screen and scrolls in a 320x240 window', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 240));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final many = [for (var i = 0; i < 12; i++) CinderMenuItem<String>(value: 'i$i', label: 'Row $i')];
    await tester.pumpWidget(_app(size: const Size(320, 240), (ctx) => Center(
          child: TextButton(
            onPressed: () => showCinderMenu<String>(ctx, at: const Offset(300, 230), entries: many),
            child: const Text('open'),
          ),
        )));
    await _tapOpen(tester);
    expect(tester.takeException(), isNull);
    final r = tester.getRect(find.byType(PanelSurface));
    expect(r.left, greaterThanOrEqualTo(0));
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.right, lessThanOrEqualTo(320));
    expect(r.bottom, lessThanOrEqualTo(240));
    expect(find.descendant(of: find.byType(PanelSurface), matching: find.byType(SingleChildScrollView)), findsOneWidget);
  });

  testWidgets('Escape closes the menu and returns null', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: _abc),
      (v) => result = v,
    ));
    await _tapOpen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PanelSurface), findsNothing);
    expect(result, isNull);
  });

  testWidgets('arrow keys move focus and Enter picks', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: _abc),
      (v) => result = v,
    ));
    await _tapOpen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, 'c');
  });

  testWidgets('a disabled item cannot be picked', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: const [
        CinderMenuItem(value: 'a', label: 'Item A', enabled: false),
        CinderMenuItem(value: 'b', label: 'Item B'),
      ]),
      (v) => result = v,
    ));
    await _tapOpen(tester);
    await tester.tap(find.text('Item A'));
    await tester.pumpAndSettle();
    expect(find.byType(PanelSurface), findsOneWidget, reason: 'still open');
    expect(result, 'unset');
    await tester.tap(find.text('Item B'));
    await tester.pumpAndSettle();
    expect(result, 'b');
  });

  testWidgets('a checked item shows a check icon and an unchecked one does not', (tester) async {
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: const [
        CinderMenuItem(value: 'a', label: 'On', checked: true),
        CinderMenuItem(value: 'b', label: 'Off', checked: false),
        CinderMenuItem(value: 'c', label: 'Plain'),
      ]),
      (_) {},
    ));
    await _tapOpen(tester);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('a destructive label uses destructiveColor of the palette', (tester) async {
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, palette: _p, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: const [
        CinderMenuItem(value: 'x', label: 'Delete', destructive: true),
      ]),
      (_) {},
    ));
    await _tapOpen(tester);
    final text = tester.widget<Text>(find.text('Delete'));
    expect(text.style?.color, destructiveColor(_p));
  });

  testWidgets('an item can show its own leading widget instead of an icon', (tester) async {
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: const [
        CinderMenuItem(value: 'x', label: 'Ext', leading: SizedBox(key: Key('lead'), width: 18, height: 18)),
      ]),
      (_) {},
    ));
    await _tapOpen(tester);
    expect(find.byKey(const Key('lead')), findsOneWidget);
  });

  testWidgets('a second menu replaces the first', (tester) async {
    String? first = 'unset';
    await tester.pumpWidget(_app((ctx) => Center(
          child: TextButton(
            onPressed: () async {
              final f = showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: _abc);
              unawaited2(f.then((v) => first = v));
              showCinderMenu<String>(ctx, at: const Offset(200, 200), entries: _abc);
            },
            child: const Text('open'),
          ),
        )));
    await _tapOpen(tester);
    expect(find.byType(PanelSurface), findsOneWidget);
    expect(first, isNull, reason: 'the first menu was closed without a pick');
  });

  testWidgets('there is no animation when animations are disabled', (tester) async {
    await tester.pumpWidget(_app(reduce: true, (ctx) => Center(
          child: TextButton(
            onPressed: () => showCinderMenu<String>(ctx, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: _abc),
            child: const Text('open'),
          ),
        )));
    await tester.tap(find.text('open'));
    await tester.pump();
    expect(find.byType(PanelSurface), findsOneWidget);
  });

  testWidgets('a glass menu uses the glass surface', (tester) async {
    await tester.pumpWidget(_opener(
      (ctx) => showCinderMenu<String>(ctx,
          style: CinderMenuStyle.glass, anchor: const Rect.fromLTWH(10, 10, 20, 20), entries: _abc),
      (_) {},
    ));
    await _tapOpen(tester);
    expect(tester.widget<PanelSurface>(find.byType(PanelSurface)).glass, isTrue);
  });

  for (final p in [...kPalettes, kPrivatePalette]) {
    test('${p.id}: destructiveColor has at least 4.5:1 contrast on the panel', () {
      expect(contrastRatio(destructiveColor(p), panelColor(p)), greaterThanOrEqualTo(4.5));
    });
  }
}

void unawaited2(Future<void> f) {}
