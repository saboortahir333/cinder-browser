import 'package:flutter/material.dart';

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

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.chrome,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
