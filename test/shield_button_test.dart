import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/shield_button.dart';

Future<void> _show(
  WidgetTester tester, {
  int blocked = 0,
  bool on = true,
  VoidCallback? onPressed,
  BrowserPalette? palette,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ShieldButton(
            palette: palette ?? kPalettes.first,
            blocked: blocked,
            on: on,
            onPressed: onPressed ?? () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shield button shows the count badge', (tester) async {
    await _show(tester, blocked: 12);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('badge is hidden at zero', (tester) async {
    await _show(tester);
    expect(find.text('0'), findsNothing);
    expect(find.byIcon(Icons.shield_rounded), findsOneWidget);
  });

  testWidgets('badge shows 99+ above 99', (tester) async {
    await _show(tester, blocked: 100);
    expect(find.text('99+'), findsOneWidget);
    expect(find.text('100'), findsNothing);
    await _show(tester, blocked: 99);
    expect(find.text('99'), findsOneWidget);
  });

  testWidgets('dimmed when protection is off', (tester) async {
    await _show(tester, blocked: 7, on: false);
    expect(find.byTooltip('Protection is off for this site'), findsOneWidget);
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    expect(find.byIcon(Icons.shield_rounded), findsNothing);
    expect(find.text('7'), findsNothing, reason: 'nothing is being blocked, so no count');
  });

  testWidgets('the tooltip says what was blocked on this site (the count is per site, since Cinder started)', (tester) async {
    await _show(tester, blocked: 12);
    expect(find.byTooltip('Protection on · 12 blocked on this site'), findsOneWidget);
    await _show(tester);
    expect(find.byTooltip('Protection on · nothing blocked on this site yet'), findsOneWidget);
  });

  testWidgets('semantics label names the count', (tester) async {
    final handle = tester.ensureSemantics();
    await _show(tester, blocked: 12);
    expect(find.bySemanticsLabel('Protection on · 12 blocked on this site'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('tapping it calls onPressed', (tester) async {
    var taps = 0;
    await _show(tester, blocked: 3, onPressed: () => taps++);
    await tester.tap(find.byType(ShieldButton));
    expect(taps, 1);
  });
}
