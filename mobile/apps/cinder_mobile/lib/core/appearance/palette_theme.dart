import 'package:flutter/material.dart';

import '../theme/cinder_tokens.dart';
import 'browser_palette.dart';

/// Builds the app's [ThemeData] from one of the shared Cinder palettes, so the
/// phone uses exactly the colours (and contrast checks) the desktop does.
ThemeData themeFromPalette(BrowserPalette p) {
  // Text on the accent colour: whichever of white / black reads better.
  Color on(Color bg) =>
      contrastRatio(Colors.white, bg) >= contrastRatio(Colors.black, bg)
          ? Colors.white
          : Colors.black;

  final dark = p.isDark;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: p.accent,
    onPrimary: on(p.accent),
    secondary: p.accent,
    onSecondary: on(p.accent),
    error: dark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E),
    onError: dark ? Colors.black : Colors.white,
    surface: p.chrome,
    onSurface: p.ink,
    onSurfaceVariant: p.muted,
    outline: p.soft,
    outlineVariant: p.soft,
    surfaceContainerLowest: p.chrome,
    surfaceContainerLow: p.chrome,
    surfaceContainer: p.chrome,
    surfaceContainerHigh: p.raised,
    surfaceContainerHighest: p.raised,
    inverseSurface: p.ink,
    onInverseSurface: p.chrome,
  );

  // Material's own text theme, with the body font Figtree and the display and
  // headline styles in Bricolage Grotesque.
  final base = ThemeData(
    brightness: scheme.brightness,
    useMaterial3: true,
  ).textTheme.apply(
        fontFamily: CinderFonts.ui,
        bodyColor: p.ink,
        displayColor: p.ink,
      );
  TextStyle? display(TextStyle? s) =>
      s?.copyWith(fontFamily: CinderFonts.display, fontWeight: FontWeight.w700);
  final textTheme = base.copyWith(
    displayLarge: display(base.displayLarge),
    displayMedium: display(base.displayMedium),
    displaySmall: display(base.displaySmall),
    headlineLarge: display(base.headlineLarge),
    headlineMedium: display(base.headlineMedium),
    headlineSmall: display(base.headlineSmall),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: CinderFonts.ui,
    textTheme: textTheme,
    scaffoldBackgroundColor: p.chrome,
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(CinderRadii.sheet)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CinderRadii.chip),
      ),
    ),
  );
}
