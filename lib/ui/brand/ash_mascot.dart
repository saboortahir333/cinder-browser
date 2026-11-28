import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// "Ash", the Cinder salamander: the same character as on the Cinder website
/// (browser_website/src/components/brand/mascot.tsx), as a still pose.
/// Coal-black with glowing orange blotches and a flame on its head.
///
/// It is shown from a pre-rendered image ([assetPath]), not painted live:
/// painting its many gradients made the GPU compile a handful of shaders the
/// first time a panel opened (a ~250 ms freeze, measured). The image costs the
/// same as any other picture. [AshPainter] is the artwork's source of truth;
/// `tool/gen_ash_png.dart` redraws the image from it.
class AshMascot extends StatelessWidget {
  const AshMascot({super.key, this.height = 120, this.semanticLabel});

  final double height;
  final String? semanticLabel;

  static const String assetPath = 'assets/brand/ash.png';

  /// Aspect of the artwork's view box (440 x 400).
  static const double aspect = 440 / 400;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: semanticLabel ?? 'Ash, the Cinder salamander',
      excludeSemantics: true,
      child: Image.asset(
        assetPath,
        width: height * aspect,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            SizedBox(width: height * aspect, height: height),
      ),
    );
  }
}

/// Draws Ash into a 440 x 400 view box scaled to fit. [flame] is the Cinder
/// mark drawn on the head (omit it to leave the head bare).
class AshPainter extends CustomPainter {
  const AshPainter({this.flame});

  final ui.Image? flame;

  static const _rimColor = Color(0x8CFF8A3D); // #ff8a3d at 0.55

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 440, size.height / 400);
    canvas.save();
    canvas.translate((size.width - 440 * s) / 2, (size.height - 400 * s) / 2);
    canvas.scale(s);

    Paint fill(Color c) => Paint()..color = c;
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = _rimColor;

    LinearGradient vertical(List<Color> c, [List<double>? stops]) =>
        LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: c, stops: stops);

    void ellipse(double cx, double cy, double rx, double ry, Paint p, {double rotateDeg = 0}) {
      canvas.save();
      if (rotateDeg != 0) {
        canvas.translate(cx, cy);
        canvas.rotate(rotateDeg * math.pi / 180);
        canvas.translate(-cx, -cy);
      }
      canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), p);
      canvas.restore();
    }

    void filledRimmed(double cx, double cy, double rx, double ry, Color color,
        {Shader? shader, double rotateDeg = 0}) {
      final p = fill(color);
      if (shader != null) p.shader = shader;
      ellipse(cx, cy, rx, ry, p, rotateDeg: rotateDeg);
      ellipse(cx, cy, rx, ry, rim, rotateDeg: rotateDeg);
    }

    void blotch(double cx, double cy, double r) {
      ellipse(cx, cy, r * 1.5, r * 1.2, fill(const Color(0xFFFF7A2A)));
      ellipse(cx, cy, r * 0.85, r * 0.65, fill(const Color(0xFFFFD27A)));
    }

    // Warm halo so the dark body reads on dark backgrounds.
    final haloRect = Rect.fromCenter(center: const Offset(220, 250), width: 430, height: 340);
    canvas.drawOval(
      haloRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x59FF8A3D), Color(0x00FF8A3D)],
        ).createShader(haloRect),
    );
    // Ground shadow.
    ellipse(220, 380, 135, 14, fill(const Color(0x59000000)));

    // Tail.
    final tail = Path()
      ..moveTo(296, 318)
      ..cubicTo(370, 334, 420, 292, 409, 224)
      ..cubicTo(404, 197, 384, 185, 367, 192);
    Paint stroke(double w, {Color? color, Shader? shader}) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      if (shader != null) {
        p.shader = shader;
      } else {
        p.color = color!;
      }
      return p;
    }

    canvas.drawPath(tail, stroke(42, color: const Color(0x80FF8A3D)));
    canvas.drawPath(tail, stroke(38, color: const Color(0xFF150D0A)));
    canvas.drawPath(
      tail,
      stroke(
        30,
        shader: const LinearGradient(colors: [Color(0xFF2C1C16), Color(0xFF523327)])
            .createShader(const Rect.fromLTWH(296, 185, 125, 150)),
      ),
    );
    blotch(338, 327, 6);
    blotch(398, 288, 6);
    blotch(408, 232, 5.5);

    // Back legs.
    filledRimmed(128, 314, 37, 24, const Color(0xFF1D130F), rotateDeg: -20);
    filledRimmed(312, 314, 37, 24, const Color(0xFF1D130F), rotateDeg: 20);

    // Body and belly.
    final bodyRect = Rect.fromCenter(center: const Offset(220, 296), width: 206, height: 168);
    filledRimmed(
      220, 296, 103, 84, Colors.black,
      shader: vertical(const [Color(0xFF4D3026), Color(0xFF2C1C16), Color(0xFF170F0C)], const [0, 0.55, 1])
          .createShader(bodyRect),
    );
    final bellyRect = Rect.fromCenter(center: const Offset(220, 322), width: 120, height: 104);
    ellipse(
      220, 322, 60, 52,
      Paint()..shader = vertical(const [Color(0xFF7A4328), Color(0xFF3F2418)]).createShader(bellyRect),
    );
    blotch(150, 262, 9);
    blotch(292, 256, 8);
    blotch(220, 236, 7);
    blotch(190, 300, 5);
    blotch(252, 304, 5);

    // Front legs.
    for (final cx in [158.0, 282.0]) {
      filledRimmed(cx, 362, 30, 19, const Color(0xFF2C1C16));
      filledRimmed(cx - 20, 373, 8, 8, const Color(0xFF2C1C16));
      filledRimmed(cx, 379, 8, 8, const Color(0xFF2C1C16));
      filledRimmed(cx + 20, 373, 8, 8, const Color(0xFF2C1C16));
      blotch(cx, 360, 3.5);
    }

    // Head.
    final headRect = Rect.fromCenter(center: const Offset(220, 172), width: 240, height: 176);
    filledRimmed(
      220, 172, 120, 88, Colors.black,
      shader: vertical(const [Color(0xFF4D3026), Color(0xFF2C1C16), Color(0xFF170F0C)], const [0, 0.55, 1])
          .createShader(headRect),
    );
    ellipse(188, 118, 52, 15, fill(const Color(0x2EFFB25E)), rotateDeg: -14);
    blotch(136, 134, 8);
    blotch(304, 132, 7);
    blotch(168, 100, 6);
    blotch(272, 98, 6);
    blotch(220, 120, 5);

    // Cheeks.
    ellipse(128, 206, 22, 13, fill(const Color(0x80FF6A2A)));
    ellipse(312, 206, 22, 13, fill(const Color(0x80FF6A2A)));

    // Eyes, looking straight ahead.
    for (final cx in [160.0, 280.0]) {
      const cy = 166.0;
      ellipse(cx, cy, 28, 33, fill(const Color(0xFF0D0605)));
      ellipse(cx, cy, 28, 33, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x59FF8A3D));
      final irisRect = Rect.fromCircle(center: Offset(cx, cy), radius: 15);
      canvas.drawCircle(
        Offset(cx, cy),
        15,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFFFFE08A), Color(0xFFFF8A3D), Color(0xFFC8380F)],
            stops: [0, 0.6, 1],
          ).createShader(irisRect),
      );
      canvas.drawCircle(Offset(cx, cy), 8, fill(const Color(0xFF0A0402)));
      canvas.drawCircle(Offset(cx - 7, cy - 10), 6.5, fill(Colors.white));
      canvas.drawCircle(Offset(cx + 8, cy + 9), 3, fill(const Color(0xD9FFFFFF)));
    }

    // Nostrils and smile.
    canvas.drawCircle(const Offset(210, 198), 3, fill(const Color(0xFFFF8A3D)));
    canvas.drawCircle(const Offset(230, 198), 3, fill(const Color(0xFFFF8A3D)));
    canvas.drawPath(
      Path()
        ..moveTo(192, 224)
        ..quadraticBezierTo(220, 246, 248, 224),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFB25E),
    );

    // The flame on its head (svg x=184 y=24, 72 x 75).
    final f = flame;
    if (f != null) {
      canvas.drawImageRect(
        f,
        Rect.fromLTWH(0, 0, f.width.toDouble(), f.height.toDouble()),
        const Rect.fromLTWH(184, 25, 72, 72),
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AshPainter oldDelegate) => oldDelegate.flame != flame;
}
