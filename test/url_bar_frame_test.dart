import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';

void main() {
  for (final focused in [false, true]) {
    testWidgets('UrlBarFrame corners are 18 px (focused: $focused)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UrlBarFrame(
              palette: kPalettes.first,
              focused: focused,
              child: const SizedBox(),
            ),
          ),
        ),
      );
      final box = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(18));
    });
  }

  testWidgets('UrlBarFrame keeps its 36 px height', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: UrlBarFrame(palette: kPalettes.first, focused: false, child: const SizedBox()),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(UrlBarFrame)).height, 36);
  });
}
