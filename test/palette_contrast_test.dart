import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';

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
}
