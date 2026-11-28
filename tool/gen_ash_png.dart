// Redraws assets/brand/ash.png from AshPainter (the artwork's source of truth).
//
//   flutter test tool/gen_ash_png.dart
//
// Run it after changing lib/ui/brand/ash_mascot.dart. It is a test only so it
// can use the engine's rasteriser; it writes the file and checks it.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/ui/brand/ash_mascot.dart';

void main() {
  test('redraw assets/brand/ash.png', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // 1.5x the 440 x 400 view box: sharp at 2x display scaling when shown at
    // up to ~120 px tall.
    const w = 660, h = 600;
    final flameBytes = File('assets/newtab/cinder-mark.png').readAsBytesSync();
    final codec = await ui.instantiateImageCodec(flameBytes);
    final flame = (await codec.getNextFrame()).image;

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    AshPainter(flame: flame).paint(canvas, const Size(w * 1.0, h * 1.0));
    final image = await rec.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('assets/brand/ash.png')..createSync(recursive: true);
    out.writeAsBytesSync(data!.buffer.asUint8List());
    expect(out.lengthSync(), greaterThan(10 * 1024));
    // ignore: avoid_print
    print('wrote ${out.path} (${out.lengthSync()} bytes)');
  });
}
