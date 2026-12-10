import 'dart:ui' show Color;

/// The only three corner radii the app uses.
abstract final class CinderRadii {
  /// Dock and bottom sheets.
  static const double sheet = 28;

  /// Cards and tab cards.
  static const double card = 20;

  /// Chips, tiles and small controls.
  static const double chip = 14;
}

/// Bundled font families (declared in pubspec.yaml, never fetched at runtime).
abstract final class CinderFonts {
  /// Wordmark and headings.
  static const String display = 'Bricolage Grotesque';

  /// All other UI text.
  static const String ui = 'Figtree';
}

/// Cinder's signature ember colours.
abstract final class EmberColors {
  static const Color ground = Color(0xFF120A0A);
  static const Color ember = Color(0xFFFF7A3D);
  static const Color hot = Color(0xFFFFB347);
  static const Color deep = Color(0xFFC8380F);
}
