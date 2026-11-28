import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/ui/brand/ash_mascot.dart';

void main() {
  testWidgets('Ash ships as a registered image with the artwork aspect', (tester) async {
    final data = await rootBundle.load(AshMascot.assetPath);
    expect(data.lengthInBytes, greaterThan(10 * 1024));
    final img = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    }))!;
    expect(img.width / img.height, closeTo(AshMascot.aspect, 0.01));
  });

  testWidgets('AshMascot sizes itself from its height and describes itself', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(home: Center(child: AshMascot(height: 100))));
    final size = tester.getSize(find.byType(AshMascot));
    expect(size.height, 100);
    expect(size.width, closeTo(100 * AshMascot.aspect, 0.01));
    expect(find.bySemanticsLabel('Ash, the Cinder salamander'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the generator painter draws without an image for the flame', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: SizedBox(width: 220, height: 200, child: CustomPaint(painter: AshPainter())),
    ));
    expect(tester.takeException(), isNull);
  });
}
