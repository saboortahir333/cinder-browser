import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/shared/brand/ash.dart';

void paintOnce(AshPose pose, {ui.Image? flame}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  AshPainter(pose: ValueNotifier(pose), flame: flame)
      .paint(canvas, const Size(440, 400));
  recorder.endRecording().dispose();
}

void main() {
  test('AshPose.lerp returns endpoints at 0 and 1', () {
    const a = AshPose(eyeOpen: 0, bob: 2, flame: 0, glow: 0);
    const b = AshPose(eyeOpen: 1, bob: 10, flame: 1.2, glow: 1);
    final at0 = AshPose.lerp(a, b, 0);
    final at1 = AshPose.lerp(a, b, 1);
    expect(at0.eyeOpen, 0);
    expect(at0.bob, 2);
    expect(at1.eyeOpen, 1);
    expect(at1.bob, 10);
    expect(at1.flame, closeTo(1.2, 1e-9));
    final mid = AshPose.lerp(a, b, 0.5);
    expect(mid.eyeOpen, closeTo(0.5, 1e-9));
    expect(mid.bob, closeTo(6, 1e-9));
  });

  test('AshPainter paints every pose extreme without throwing', () {
    for (final eye in [0.0, 0.05, 1.0]) {
      for (final flame in [0.0, 1.0, 1.2]) {
        paintOnce(AshPose(eyeOpen: eye, flame: flame));
      }
    }
    paintOnce(const AshPose(
        lookX: -1, lookY: 1, tailSwing: 1, squash: 0.2, bob: 12, glow: 0));
    paintOnce(const AshPose(
        lookX: 1, lookY: -1, tailSwing: -1, squash: -0.2, bob: -6, glow: 1));
  });

  test('shouldRepaint is false for the same pose and flame image', () {
    final pose = ValueNotifier(const AshPose());
    final a = AshPainter(pose: pose);
    final b = AshPainter(pose: pose);
    expect(b.shouldRepaint(a), isFalse);
    expect(AshPainter(pose: ValueNotifier(const AshPose())).shouldRepaint(a),
        isTrue);
  });

  testWidgets('AshView renders at the requested height', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: AshView(
            pose: ValueNotifier(const AshPose()),
            height: 100,
            semanticLabel: 'Ash',
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.byType(AshView)).height, 100);
    expect(find.bySemanticsLabel('Ash'), findsOneWidget);
  });

  testWidgets('AshIdle renders and does not animate when animations are off',
      (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: MaterialApp(home: Scaffold(body: Center(child: AshIdle()))),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(AshIdle), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('AshIdle animates when animations are allowed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: AshIdle()))),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    // Unmount so the repeating controller is disposed.
    await tester.pumpWidget(const SizedBox());
  });
}
