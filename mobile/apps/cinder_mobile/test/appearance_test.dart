import 'package:cinder_mobile/core/appearance/appearance_controller.dart';
import 'package:cinder_mobile/core/appearance/browser_palette.dart';
import 'package:cinder_mobile/core/appearance/cinder_wallpapers.dart';
import 'package:cinder_mobile/core/appearance/palette_theme.dart';
import 'package:cinder_mobile/core/appearance/wallpaper_catalog.dart';
import 'package:cinder_mobile/features/appearance/appearance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('wallpaper catalog', () {
    test('ids are unique', () {
      final ids = WallpaperCatalog.all.map((w) => w.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('has painted wallpapers, photos and solid colours', () {
      for (final kind in WallpaperKind.values) {
        expect(
          WallpaperCatalog.all.where((w) => w.kind == kind),
          isNotEmpty,
          reason: '$kind',
        );
      }
      expect(WallpaperCatalog.all.length, greaterThanOrEqualTo(50));
    });

    test('every wallpaper belongs to a listed category', () {
      for (final w in WallpaperCatalog.all) {
        expect(WallpaperCatalog.categories, contains(w.category), reason: w.id);
      }
      for (final c in WallpaperCatalog.categories) {
        expect(WallpaperCatalog.inCategory(c), isNotEmpty, reason: c);
      }
    });

    test('desktop wallpaper ids are kept so a choice can sync later', () {
      for (final id in ['cinder-ember', 'cinder-mist-forest', 'photo-alpine-lake', 'solid-cobalt']) {
        expect(WallpaperCatalog.byId(id).id, id);
      }
    });

    test('unknown id falls back to the default', () {
      expect(WallpaperCatalog.byId('nope').id, WallpaperCatalog.defaultWallpaper.id);
      expect(WallpaperCatalog.byId(null).id, WallpaperCatalog.defaultWallpaper.id);
    });

    test('photo urls are https, portrait and sized as asked', () {
      final photo = WallpaperCatalog.all.firstWhere((w) => w.kind == WallpaperKind.photo);
      final uri = photo.photoUri(width: 1440, height: 2880)!;
      expect(uri.scheme, 'https');
      expect(uri.host, 'images.unsplash.com');
      expect(uri.queryParameters['w'], '1440');
      expect(uri.queryParameters['h'], '2880');
      expect(uri.queryParameters['fit'], 'crop');
      final thumb = photo.thumbnailUri!;
      expect(int.parse(thumb.queryParameters['w']!), lessThan(1440));
    });

    test('non-photos have no photo url', () {
      final painted = WallpaperCatalog.all.firstWhere((w) => w.kind == WallpaperKind.painted);
      expect(painted.photoUri(width: 100, height: 200), isNull);
    });

    test('light artwork asks for dark text, dark artwork for light text', () {
      expect(WallpaperCatalog.byId('cinder-fog').prefersDarkText, isTrue);
      expect(WallpaperCatalog.byId('cinder-ember').prefersDarkText, isFalse);
      expect(WallpaperCatalog.byId('solid-charcoal').prefersDarkText, isFalse);
    });
  });

  group('palettes', () {
    final all = [...kPalettes, kPrivatePalette];

    for (final p in all) {
      test('${p.id}: text and accent contrast meet WCAG AA', () {
        expect(contrastRatio(p.ink, p.chrome), greaterThanOrEqualTo(7));
        expect(contrastRatio(p.ink, p.raised), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.muted, p.chrome), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.muted, p.raised), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.accent, p.chrome), greaterThanOrEqualTo(3));
      });

      test('${p.id}: theme maps colours and keeps button text readable', () {
        final theme = themeFromPalette(p);
        expect(theme.colorScheme.primary, p.accent);
        expect(theme.colorScheme.onSurface, p.ink);
        expect(theme.colorScheme.surface, p.chrome);
        expect(theme.colorScheme.brightness, p.isDark ? Brightness.dark : Brightness.light);
        expect(
          contrastRatio(theme.colorScheme.onPrimary, theme.colorScheme.primary),
          greaterThanOrEqualTo(3),
        );
      });
    }

    test('theme ids are unique', () {
      expect(kPalettes.map((p) => p.id).toSet().length, kPalettes.length);
    });
  });

  group('painted wallpapers', () {
    test('library has the new categories and unique ids', () {
      final ids = CinderWallpapers.library.map((s) => s.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(CinderWallpapers.library.length, greaterThanOrEqualTo(28));
    });
  });

  group('appearance controller', () {
    test('follows the phone until a theme is picked', () {
      final c = AppearanceController();
      expect(c.paletteFor(Brightness.dark).id, 'cinder-dark');
      expect(c.paletteFor(Brightness.light).id, 'cinder');
      final ember = kPalettes.firstWhere((p) => p.id == 'ember');
      c.setPalette(ember);
      expect(c.followSystem, isFalse);
      expect(c.paletteFor(Brightness.light).id, 'ember');
      c.useSystemTheme();
      expect(c.paletteFor(Brightness.light).id, 'cinder');
    });

    test('soften is clamped and wallpaper changes notify', () {
      final c = AppearanceController();
      var notified = 0;
      c.addListener(() => notified++);
      c.setSoften(5);
      expect(c.soften, AppearanceController.maxSoften);
      c.setSoften(-1);
      expect(c.soften, 0);
      c.setWallpaper(WallpaperCatalog.byId('cinder-aurora'));
      expect(c.wallpaper.id, 'cinder-aurora');
      c.setWallpaper(WallpaperCatalog.byId('cinder-aurora')); // same: no notify
      expect(notified, 3);
    });
  });

  group('appearance page', () {
    Widget host(AppearanceController c) => AppearanceScope(
          controller: c,
          child: const MaterialApp(home: AppearancePage()),
        );

    testWidgets('picking a theme card switches the theme', (tester) async {
      final semantics = tester.ensureSemantics();
      final c = AppearanceController();
      await tester.pumpWidget(host(c));
      expect(find.text('Match phone light / dark'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('Ember theme')));
      await tester.pump();
      expect(c.chosenPalette.id, 'ember');
      expect(c.followSystem, isFalse);
      semantics.dispose();
    });

    testWidgets('wallpaper tab lists painted wallpapers and opens a preview', (tester) async {
      final semantics = tester.ensureSemantics();
      final c = AppearanceController();
      await tester.pumpWidget(host(c));
      await tester.tap(find.text('Wallpapers'));
      await tester.pumpAndSettle();
      expect(find.text('Cinder originals'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('Aurora wallpaper')));
      await tester.pumpAndSettle();
      expect(find.text('Set as wallpaper'), findsOneWidget);
      await tester.tap(find.text('Set as wallpaper'));
      await tester.pumpAndSettle();
      expect(c.wallpaper.id, 'cinder-aurora');
      semantics.dispose();
    });
  });
}
