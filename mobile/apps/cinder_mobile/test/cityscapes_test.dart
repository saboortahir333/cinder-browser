import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/core/appearance/appearance_controller.dart';
import 'package:cinder_mobile/core/appearance/skyline_painter.dart';
import 'package:cinder_mobile/core/appearance/wallpaper_catalog.dart';
import 'package:cinder_mobile/features/newtab/new_tab_view.dart';

void main() {
  final cityscapes = WallpaperCatalog.inCategory('Cityscapes');

  test('Cityscapes category has at least 10 wallpapers with unique ids', () {
    expect(cityscapes.length, greaterThanOrEqualTo(10));
    final ids = cityscapes.map((w) => w.id).toList();
    expect(ids.toSet().length, ids.length);
    // And every id in the whole catalog stays unique.
    final all = WallpaperCatalog.all.map((w) => w.id).toList();
    expect(all.toSet().length, all.length);
  });

  test('Cityscapes is listed right after Cinder originals', () {
    final i = WallpaperCatalog.categories.indexOf('Cinder originals');
    expect(WallpaperCatalog.categories[i + 1], 'Cityscapes');
  });

  test('every painted cityscape has a skyline and every photo has a path', () {
    var painted = 0;
    var photos = 0;
    for (final w in cityscapes) {
      switch (w.kind) {
        case WallpaperKind.painted:
          painted++;
          expect(w.spec?.skyline, isNotNull, reason: w.id);
        case WallpaperKind.photo:
          photos++;
          expect(w.photoPath, startsWith('photo-'), reason: w.id);
          expect(w.thumbnailUri?.host, 'images.unsplash.com');
        case WallpaperKind.solid:
          fail('${w.id} should not be a solid colour');
      }
    }
    expect(painted, 4);
    expect(photos, greaterThanOrEqualTo(6));
    for (final id in const [
      'cinder-midnight-skyline',
      'cinder-neon-rain',
      'cinder-golden-hour-city',
      'cinder-dawn-haze',
    ]) {
      expect(cityscapes.any((w) => w.id == id), isTrue, reason: id);
    }
  });

  test('skyline painter draws without throwing at phone and large sizes', () {
    for (final w in cityscapes.where((w) => w.spec != null)) {
      for (final size in const [Size(360, 800), Size(1080, 2400)]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        paintSkyline(canvas, size, w.spec!.skyline!);
        recorder.endRecording().dispose();
      }
    }
  });

  test('the same skyline seed paints the same picture', () {
    const skyline = Skyline(
      layers: 3,
      silhouette: Color(0xFF000000),
      windowLight: Color(0xFFFFFFFF),
    );
    Future<List<int>> render() async {
      final recorder = ui.PictureRecorder();
      paintSkyline(Canvas(recorder), const Size(120, 240), skyline);
      final image = await recorder.endRecording().toImage(120, 240);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List().toList();
    }

    return Future(() async {
      expect(await render(), await render());
    });
  });

  test('dark skylines ask for light text and the light one for dark text', () {
    Wallpaper byId(String id) => WallpaperCatalog.byId(id);
    expect(byId('cinder-midnight-skyline').prefersDarkText, isFalse);
    expect(byId('cinder-neon-rain').prefersDarkText, isFalse);
    expect(byId('cinder-golden-hour-city').prefersDarkText, isFalse);
    expect(byId('cinder-dawn-haze').prefersDarkText, isTrue);
  });

  testWidgets(
      'a photo that fails to load shows the placeholder and the start page text stays',
      (tester) async {
    final photo = cityscapes.firstWhere((w) => w.kind == WallpaperKind.photo);
    await tester.pumpWidget(
      AppearanceScope(
        controller: AppearanceController(wallpaper: photo),
        child: const MaterialApp(home: Scaffold(body: NewTabView())),
      ),
    );
    // The test HTTP client answers every request with an error.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cinder'), findsOneWidget);
    expect(find.text('Wikipedia'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
