import 'dart:math';

import 'package:flutter/material.dart';

/// A layered city silhouette painted over a wallpaper's glow: bands of
/// buildings, the farthest ones paler and shorter, the nearest ones solid,
/// with lit windows and the odd spire.
class Skyline {
  const Skyline({
    required this.layers,
    required this.silhouette,
    required this.windowLight,
    this.windowDensity = 0.35,
    this.seed = 3,
  });

  /// How many bands of buildings (1 to 4 read well).
  final int layers;

  /// Colour of the nearest buildings; farther bands fade toward the sky.
  final Color silhouette;

  /// Colour of lit windows.
  final Color windowLight;

  /// Share of window cells that are lit, 0..1.
  final double windowDensity;

  /// The same seed always paints the same city.
  final int seed;
}

/// Paints [skyline] along the bottom of [size]. Everything is proportional to
/// the canvas, so a phone and a tablet get the same picture.
void paintSkyline(Canvas canvas, Size size, Skyline skyline) {
  if (size.isEmpty || skyline.layers <= 0) return;
  final rng = Random(skyline.seed);
  final fill = Paint();
  final lit = Paint();
  // One window cell is about 1/60 of the width, so the amount of drawing does
  // not grow with the screen resolution.
  final cell = size.width / 60;

  for (var layer = 0; layer < skyline.layers; layer++) {
    final depth = skyline.layers == 1 ? 1.0 : layer / (skyline.layers - 1);
    final maxHeight = size.height * (0.16 + 0.14 * depth);
    fill.color = skyline.silhouette.withValues(alpha: 0.42 + 0.58 * depth);

    var x = -size.width * 0.02;
    while (x < size.width) {
      final width = size.width * (0.045 + rng.nextDouble() * 0.07) * (1.1 - 0.3 * depth);
      final height = maxHeight * (0.35 + rng.nextDouble() * 0.65);
      final top = size.height - height;
      canvas.drawRect(Rect.fromLTWH(x, top, width, height + 1), fill);

      // The odd spire or antenna.
      if (rng.nextDouble() < 0.14) {
        final spireHeight = height * (0.18 + rng.nextDouble() * 0.2);
        canvas.drawRect(
          Rect.fromLTWH(x + width * 0.45, top - spireHeight, width * 0.1, spireHeight + 1),
          fill,
        );
      }

      // Lit windows; the nearest layers are brighter and busier.
      final columns = max(1, (width / cell).floor() - 1);
      final rows = max(1, (height / (cell * 1.5)).floor() - 1);
      final density = skyline.windowDensity * (0.55 + 0.45 * depth);
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < columns; c++) {
          if (rng.nextDouble() >= density) continue;
          lit.color = skyline.windowLight
              .withValues(alpha: (0.35 + rng.nextDouble() * 0.6) * (0.5 + 0.5 * depth));
          canvas.drawRect(
            Rect.fromLTWH(
              x + cell * 0.5 + c * cell,
              top + cell * 0.8 + r * cell * 1.5,
              cell * 0.45,
              cell * 0.7,
            ),
            lit,
          );
        }
      }

      x += width + size.width * rng.nextDouble() * 0.008;
    }
  }
}
