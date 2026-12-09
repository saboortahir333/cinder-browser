import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/ui/chrome/panels.dart' show destructiveColor, kGlassDestructive, panelColor;
import 'package:saboor_browser/ui/chrome/screen_widgets.dart' show ScreenHeader;
import 'package:saboor_browser/ui/start/cards/home_card.dart' show kHomeCardSubtitle, kHomeCardTint, kHomeCardTintHover;
import 'package:saboor_browser/ui/wallpapers/cinder_wallpapers.dart';

/// [fg] drawn over [bg] (opaque result).
Color _over(Color fg, Color bg) => Color.alphaBlend(fg, bg);

void main() {
  final all = [...kPalettes, kPrivatePalette];
  for (final p in all) {
    test('${p.id}: text and accents meet WCAG AA', () {
      expect(contrastRatio(p.ink, p.chrome), greaterThanOrEqualTo(7), reason: 'body text on toolbar');
      expect(contrastRatio(p.ink, p.raised), greaterThanOrEqualTo(4.5), reason: 'text on tab strip');
      expect(contrastRatio(p.muted, p.chrome), greaterThanOrEqualTo(4.5), reason: 'secondary text');
      expect(contrastRatio(p.muted, p.raised), greaterThanOrEqualTo(4.5), reason: 'secondary text on strip');
      expect(contrastRatio(p.accent, p.chrome), greaterThanOrEqualTo(3), reason: 'focus ring / accent vs surface');
    });
  }

  final gradients = kPalettes.where((p) => p.hasGradient).toList();

  test('there is a rich set of gradient themes, light and dark', () {
    expect(gradients.length, greaterThanOrEqualTo(8));
    expect(gradients.where((p) => p.isDark), isNotEmpty);
    expect(gradients.where((p) => !p.isDark), isNotEmpty);
    expect(kPalettes.map((p) => p.id).toSet().length, kPalettes.length, reason: 'ids are unique');
  });

  for (final p in gradients) {
    test('${p.id}: every gradient stop keeps text readable', () {
      for (final stop in p.gradient!) {
        expect(contrastRatio(p.ink, stop), greaterThanOrEqualTo(4.8), reason: 'inactive tab title on $stop');
        expect(contrastRatio(p.onChromeMuted, stop), greaterThanOrEqualTo(4.5), reason: 'hint text on the bar, $stop');
        // Selected tab and address field: a veil over the stop.
        final veiled = _over(gradientVeil(p), stop);
        expect(contrastRatio(p.ink, veiled), greaterThanOrEqualTo(7), reason: 'typed text on $stop');
        expect(contrastRatio(p.muted, veiled), greaterThanOrEqualTo(4.5), reason: 'hint text on $stop');
      }
      // The focused field is opaque.
      expect(contrastRatio(p.ink, p.fieldFocused), greaterThanOrEqualTo(7));
    });

    test('${p.id}: top-of-window surfaces are transparent so the gradient shows', () {
      expect(p.frame, Colors.transparent);
      expect(p.toolbar, Colors.transparent);
      expect(p.chromeGradient, isNotNull);
      expect(p.chromeGradient!.colors, p.gradient);
    });
  }

  test('solid themes keep their opaque strip and toolbar', () {
    final solid = kPalettes.firstWhere((p) => !p.hasGradient);
    expect(solid.frame, solid.raised);
    expect(solid.toolbar, solid.chrome);
    expect(solid.chromeGradient, isNull);
    expect(solid.fieldFocused, solid.chrome);
  });

  test('high contrast mode overrides theme and private theme', () {
    expect(
      effectivePalette(kPalettes.first, isPrivate: true, highContrast: true, platformBrightness: Brightness.dark).id,
      'high-contrast',
    );
    expect(
      effectivePalette(kPalettes.first, isPrivate: false, highContrast: true, platformBrightness: Brightness.light).id,
      'high-contrast-light',
    );
    expect(
      effectivePalette(kPalettes.first, isPrivate: true, highContrast: false, platformBrightness: Brightness.light).id,
      'private',
    );
  });

  test('a gradient theme never shows through high contrast or private windows', () {
    final g = gradients.first;
    expect(effectivePalette(g, isPrivate: true, highContrast: false, platformBrightness: Brightness.light).hasGradient,
        isFalse);
    expect(effectivePalette(g, isPrivate: false, highContrast: true, platformBrightness: Brightness.light).hasGradient,
        isFalse);
  });
  // ----- surfaces added by the UI refresh -----------------------------------

  group('refreshed UI', () {
    for (final p in all) {
      test('${p.id}: menu text meets AA on the panel surface', () {
        final panel = panelColor(p);
        expect(contrastRatio(p.ink, panel), greaterThanOrEqualTo(4.5), reason: 'menu item text');
        expect(contrastRatio(p.muted, panel), greaterThanOrEqualTo(4.5), reason: 'shortcut hints');
        expect(contrastRatio(destructiveColor(p), panel), greaterThanOrEqualTo(4.5), reason: 'destructive item');
      });

      test('${p.id}: screens (History, Bookmarks, Downloads) are legible over a page', () {
        // The frame is nearly opaque and the page behind it can be anything, so
        // check the worst page: pure white and pure black.
        final dark = p.isDark;
        final solid = p.id.startsWith('high-contrast');
        for (final page in [Colors.white, Colors.black]) {
          for (final a in [dark ? 0.96 : 0.97, dark ? 0.92 : 0.94]) {
            final surface = _over(p.chrome.withValues(alpha: solid ? 1 : a), page);
            expect(contrastRatio(p.ink, surface), greaterThanOrEqualTo(4.5), reason: 'title and rows over $page');
            expect(contrastRatio(p.muted, surface), greaterThanOrEqualTo(4.5), reason: 'subtitles over $page');
          }
        }
        // The header's icon on its accent tile, at both ends of the gradient (non-text: 3:1).
        final icon = ScreenHeader.iconColorFor(p);
        expect(contrastRatio(icon, p.accent.withValues(alpha: 0.95)), greaterThanOrEqualTo(3), reason: 'icon on tile start');
        expect(contrastRatio(icon, Color.lerp(p.accent, Colors.black, 0.28)!), greaterThanOrEqualTo(3), reason: 'icon on tile end');
      });

      test('${p.id}: the dimmed shield (protection off) is still visible on the toolbar', () {
        expect(contrastRatio(p.muted.withValues(alpha: 0.7), p.chrome), greaterThanOrEqualTo(3));
      });
    }

    test('dark glass menus: light text meets AA over any page', () {
      for (final page in [Colors.white, Colors.black]) {
        for (final glass in [const Color(0xF2181820), const Color(0xF2202028)]) {
          final surface = _over(glass, page);
          final hovered = _over(Colors.white.withValues(alpha: 0.14), surface);
          for (final bg in [surface, hovered]) {
            expect(contrastRatio(_over(const Color(0xF2FFFFFF), bg), bg), greaterThanOrEqualTo(4.5), reason: 'item text');
            expect(contrastRatio(_over(const Color(0xB3FFFFFF), bg), bg), greaterThanOrEqualTo(4.5), reason: 'shortcut hint');
            expect(contrastRatio(kGlassDestructive, bg), greaterThanOrEqualTo(4.5), reason: 'destructive item');
          }
        }
      }
    });

    // Cards sit on wallpaper artwork. Worst case per wallpaper: its brightest
    // places (every glow stacked on either end of the base gradient) with the
    // page scrim ignored.
    for (final w in CinderWallpapers.library) {
      test('${w.id}: card text meets AA on the card surface at its brightest', () {
        final bgs = <Color>[w.top, w.bottom];
        for (final base in [w.top, w.bottom]) {
          var stacked = base;
          for (final b in w.blobs) {
            bgs.add(_over(b.color.withValues(alpha: b.opacity), base));
            stacked = _over(b.color.withValues(alpha: b.opacity), stacked);
          }
          bgs.add(stacked);
        }
        for (final tint in [kHomeCardTint, kHomeCardTintHover]) {
          // FrostedSurface: gradient from 1.35x to 0.85x of the tint's alpha.
          for (final k in [1.35, 0.85]) {
            final layer = tint.withValues(alpha: (tint.a * k).clamp(0.0, 1.0));
            for (final bg in bgs) {
              final card = _over(layer, bg);
              expect(contrastRatio(_over(const Color(0xCCFFFFFF), card), card), greaterThanOrEqualTo(4.5),
                  reason: 'card title on $bg');
              expect(contrastRatio(_over(kHomeCardSubtitle, card), card), greaterThanOrEqualTo(4.5),
                  reason: 'card subtitle on $bg');
            }
          }
        }
      });
    }
  });
}
