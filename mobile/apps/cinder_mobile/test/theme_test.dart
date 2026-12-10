import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/core/appearance/appearance_controller.dart';
import 'package:cinder_mobile/core/appearance/browser_palette.dart';
import 'package:cinder_mobile/core/appearance/palette_theme.dart';
import 'package:cinder_mobile/core/theme/cinder_tokens.dart';

void main() {
  BrowserPalette byId(String id) => kPalettes.firstWhere((p) => p.id == id);

  test('themeFromPalette uses Figtree for body text and Bricolage for display',
      () {
    final theme = themeFromPalette(byId('ember'));
    expect(theme.textTheme.bodyMedium?.fontFamily, CinderFonts.ui);
    expect(theme.textTheme.displaySmall?.fontFamily, CinderFonts.display);
    expect(theme.textTheme.headlineSmall?.fontFamily, CinderFonts.display);
  });

  test('themeFromPalette styles sheets and snack bars with the token radii', () {
    final theme = themeFromPalette(byId('ember'));
    final sheet = theme.bottomSheetTheme.shape as RoundedRectangleBorder;
    expect(
      sheet.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(CinderRadii.sheet)),
    );
    expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
  });

  test('ember colours match the brand values', () {
    expect(EmberColors.ground, const Color(0xFF120A0A));
    expect(EmberColors.ember, const Color(0xFFFF7A3D));
    expect(EmberColors.hot, const Color(0xFFFFB347));
    expect(EmberColors.deep, const Color(0xFFC8380F));
  });

  test('AppearanceController followSystem false starts on the chosen palette',
      () {
    final c = AppearanceController(palette: byId('ember'), followSystem: false);
    expect(c.followSystem, isFalse);
    expect(c.paletteFor(Brightness.light).id, 'ember');
    expect(c.paletteFor(Brightness.dark).id, 'ember');
  });

  test('default controller still follows the phone', () {
    final c = AppearanceController();
    expect(c.followSystem, isTrue);
    expect(c.paletteFor(Brightness.dark).id, 'cinder-dark');
    expect(c.paletteFor(Brightness.light).id, 'cinder');
  });
}
