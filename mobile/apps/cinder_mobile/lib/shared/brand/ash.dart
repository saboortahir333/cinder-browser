import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Everything about Ash that can change from frame to frame.
///
/// Ranges: [eyeOpen] 0..1, [lookX]/[lookY] -1..1, [tailSwing] -1..1,
/// [flame] 0..1.2, [glow] 0..1. [bob] is a vertical offset in view-box units
/// (positive is up) and [squash] stretches Ash down (positive) or up
/// (negative) from the ground.
@immutable
class AshPose {
  const AshPose({
    this.eyeOpen = 1,
    this.lookX = 0,
    this.lookY = 0,
    this.bob = 0,
    this.squash = 0,
    this.tailSwing = 0,
    this.flame = 1,
    this.glow = 1,
  });

  final double eyeOpen;
  final double lookX;
  final double lookY;
  final double bob;
  final double squash;
  final double tailSwing;
  final double flame;
  final double glow;

  static AshPose lerp(AshPose a, AshPose b, double t) {
    double l(double x, double y) => x + (y - x) * t;
    return AshPose(
      eyeOpen: l(a.eyeOpen, b.eyeOpen),
      lookX: l(a.lookX, b.lookX),
      lookY: l(a.lookY, b.lookY),
      bob: l(a.bob, b.bob),
      squash: l(a.squash, b.squash),
      tailSwing: l(a.tailSwing, b.tailSwing),
      flame: l(a.flame, b.flame),
      glow: l(a.glow, b.glow),
    );
  }
}

/// Aspect of the artwork's view box (440 x 400).
const double kAshAspect = 440 / 400;

/// The parts of Ash that never move on their own (legs, body, belly, head,
/// cheeks, nostrils, smile), recorded once and replayed every frame so live
/// animation does not recompile gradients.
ui.Picture? _staticArt;

ui.Picture _staticPicture() {
  return _staticArt ??= _recordStatic();
}

const _rimColor = Color(0x8CFF8A3D); // #ff8a3d at 0.55

Paint _fill(Color c) => Paint()..color = c;

void _ellipse(Canvas canvas, double cx, double cy, double rx, double ry,
    Paint p,
    {double rotateDeg = 0}) {
  canvas.save();
  if (rotateDeg != 0) {
    canvas.translate(cx, cy);
    canvas.rotate(rotateDeg * math.pi / 180);
    canvas.translate(-cx, -cy);
  }
  canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2),
      p);
  canvas.restore();
}

void _filledRimmed(
    Canvas canvas, double cx, double cy, double rx, double ry, Color color,
    {Shader? shader, double rotateDeg = 0}) {
  final p = _fill(color);
  if (shader != null) p.shader = shader;
  final rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..color = _rimColor;
  _ellipse(canvas, cx, cy, rx, ry, p, rotateDeg: rotateDeg);
  _ellipse(canvas, cx, cy, rx, ry, rim, rotateDeg: rotateDeg);
}

void _blotch(Canvas canvas, double cx, double cy, double r) {
  _ellipse(canvas, cx, cy, r * 1.5, r * 1.2, _fill(const Color(0xFFFF7A2A)));
  _ellipse(canvas, cx, cy, r * 0.85, r * 0.65, _fill(const Color(0xFFFFD27A)));
}

LinearGradient _vertical(List<Color> c, [List<double>? stops]) =>
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: c,
      stops: stops,
    );

ui.Picture _recordStatic() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  // Back legs.
  _filledRimmed(canvas, 128, 314, 37, 24, const Color(0xFF1D130F),
      rotateDeg: -20);
  _filledRimmed(canvas, 312, 314, 37, 24, const Color(0xFF1D130F),
      rotateDeg: 20);

  // Body and belly.
  final bodyRect =
      Rect.fromCenter(center: const Offset(220, 296), width: 206, height: 168);
  _filledRimmed(
    canvas, 220, 296, 103, 84, Colors.black,
    shader: _vertical(
      const [Color(0xFF4D3026), Color(0xFF2C1C16), Color(0xFF170F0C)],
      const [0, 0.55, 1],
    ).createShader(bodyRect),
  );
  final bellyRect =
      Rect.fromCenter(center: const Offset(220, 322), width: 120, height: 104);
  _ellipse(
    canvas, 220, 322, 60, 52,
    Paint()
      ..shader = _vertical(const [Color(0xFF7A4328), Color(0xFF3F2418)])
          .createShader(bellyRect),
  );
  _blotch(canvas, 150, 262, 9);
  _blotch(canvas, 292, 256, 8);
  _blotch(canvas, 220, 236, 7);
  _blotch(canvas, 190, 300, 5);
  _blotch(canvas, 252, 304, 5);

  // Front legs.
  for (final cx in [158.0, 282.0]) {
    _filledRimmed(canvas, cx, 362, 30, 19, const Color(0xFF2C1C16));
    _filledRimmed(canvas, cx - 20, 373, 8, 8, const Color(0xFF2C1C16));
    _filledRimmed(canvas, cx, 379, 8, 8, const Color(0xFF2C1C16));
    _filledRimmed(canvas, cx + 20, 373, 8, 8, const Color(0xFF2C1C16));
    _blotch(canvas, cx, 360, 3.5);
  }

  // Head.
  final headRect =
      Rect.fromCenter(center: const Offset(220, 172), width: 240, height: 176);
  _filledRimmed(
    canvas, 220, 172, 120, 88, Colors.black,
    shader: _vertical(
      const [Color(0xFF4D3026), Color(0xFF2C1C16), Color(0xFF170F0C)],
      const [0, 0.55, 1],
    ).createShader(headRect),
  );
  _ellipse(canvas, 188, 118, 52, 15, _fill(const Color(0x2EFFB25E)),
      rotateDeg: -14);
  _blotch(canvas, 136, 134, 8);
  _blotch(canvas, 304, 132, 7);
  _blotch(canvas, 168, 100, 6);
  _blotch(canvas, 272, 98, 6);
  _blotch(canvas, 220, 120, 5);

  // Cheeks.
  _ellipse(canvas, 128, 206, 22, 13, _fill(const Color(0x80FF6A2A)));
  _ellipse(canvas, 312, 206, 22, 13, _fill(const Color(0x80FF6A2A)));

  // Nostrils and smile.
  canvas.drawCircle(const Offset(210, 198), 3, _fill(const Color(0xFFFF8A3D)));
  canvas.drawCircle(const Offset(230, 198), 3, _fill(const Color(0xFFFF8A3D)));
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

  return recorder.endRecording();
}

/// Draws Ash into a 440 x 400 view box scaled to fit. [flame] is the Cinder
/// mark drawn on the head (omit it to leave the head bare). It repaints
/// whenever [pose] changes, without rebuilding any widget.
class AshPainter extends CustomPainter {
  AshPainter({required this.pose, this.flame}) : super(repaint: pose);

  final ValueListenable<AshPose> pose;
  final ui.Image? flame;

  @override
  void paint(Canvas canvas, Size size) {
    final p = pose.value;
    final s = math.min(size.width / 440, size.height / 400);
    canvas.save();
    canvas.translate((size.width - 440 * s) / 2, (size.height - 400 * s) / 2);
    canvas.scale(s);

    // Warm halo so the dark body reads on dark backgrounds.
    if (p.glow > 0) {
      final haloRect = Rect.fromCenter(
          center: const Offset(220, 250), width: 430, height: 340);
      final a = (0x59 * p.glow.clamp(0, 1)).round();
      canvas.drawOval(
        haloRect,
        Paint()
          ..shader = RadialGradient(
            colors: [Color.fromARGB(a, 0xFF, 0x8A, 0x3D), const Color(0x00FF8A3D)],
          ).createShader(haloRect),
      );
    }
    // Ground shadow (stays on the ground while Ash hops).
    final shadowScale = (1 - (p.bob / 120)).clamp(0.6, 1.2).toDouble();
    _ellipse(canvas, 220, 380, 135 * shadowScale, 14 * shadowScale,
        _fill(const Color(0x59000000)));

    // Everything else moves with the hop and squash, pivoting on the ground.
    canvas.save();
    canvas.translate(220, 380);
    canvas.scale(1 + p.squash * 0.5, 1 - p.squash);
    canvas.translate(-220, -380 - p.bob);

    _paintTail(canvas, p.tailSwing);
    canvas.drawPicture(_staticPicture());
    _paintEyes(canvas, p);
    _paintFlame(canvas, p.flame);

    canvas.restore();
    canvas.restore();
  }

  void _paintTail(Canvas canvas, double swing) {
    canvas.save();
    canvas.translate(296, 318);
    canvas.rotate(swing * 0.18);
    canvas.translate(-296, -318);
    final tail = Path()
      ..moveTo(296, 318)
      ..cubicTo(370, 334, 420, 292, 409, 224)
      ..cubicTo(404, 197, 384, 185, 367, 192);
    Paint stroke(double w, {Color? color, Shader? shader}) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      if (shader != null) {
        paint.shader = shader;
      } else {
        paint.color = color!;
      }
      return paint;
    }

    canvas.drawPath(tail, stroke(42, color: const Color(0x80FF8A3D)));
    canvas.drawPath(tail, stroke(38, color: const Color(0xFF150D0A)));
    canvas.drawPath(
      tail,
      stroke(
        30,
        shader: const LinearGradient(
                colors: [Color(0xFF2C1C16), Color(0xFF523327)])
            .createShader(const Rect.fromLTWH(296, 185, 125, 150)),
      ),
    );
    _blotch(canvas, 338, 327, 6);
    _blotch(canvas, 398, 288, 6);
    _blotch(canvas, 408, 232, 5.5);
    canvas.restore();
  }

  void _paintEyes(Canvas canvas, AshPose p) {
    const cy = 166.0;
    final open = p.eyeOpen.clamp(0, 1).toDouble();
    for (final cx in [160.0, 280.0]) {
      if (open < 0.12) {
        // Closed: a calm curved lid.
        canvas.drawPath(
          Path()
            ..moveTo(cx - 24, cy)
            ..quadraticBezierTo(cx, cy + 14, cx + 24, cy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFFB25E),
        );
        continue;
      }
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(1, open);
      canvas.translate(-cx, -cy);
      _ellipse(canvas, cx, cy, 28, 33, _fill(const Color(0xFF0D0605)));
      _ellipse(
          canvas,
          cx,
          cy,
          28,
          33,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0x59FF8A3D));
      final ix = cx + p.lookX * 6;
      final iy = cy + p.lookY * 7;
      final irisRect = Rect.fromCircle(center: Offset(ix, iy), radius: 15);
      canvas.drawCircle(
        Offset(ix, iy),
        15,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFFFFE08A), Color(0xFFFF8A3D), Color(0xFFC8380F)],
            stops: [0, 0.6, 1],
          ).createShader(irisRect),
      );
      canvas.drawCircle(Offset(ix, iy), 8, _fill(const Color(0xFF0A0402)));
      canvas.drawCircle(Offset(ix - 7, iy - 10), 6.5, _fill(Colors.white));
      canvas.drawCircle(
          Offset(ix + 8, iy + 9), 3, _fill(const Color(0xD9FFFFFF)));
      canvas.restore();
    }
  }

  void _paintFlame(Canvas canvas, double scale) {
    final f = flame;
    if (f == null || scale <= 0.01) return;
    // Grows from the base of the flame (bottom centre of its 72 x 72 box).
    canvas.save();
    canvas.translate(220, 97);
    canvas.scale(scale);
    canvas.translate(-220, -97);
    canvas.drawImageRect(
      f,
      Rect.fromLTWH(0, 0, f.width.toDouble(), f.height.toDouble()),
      const Rect.fromLTWH(184, 25, 72, 72),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AshPainter oldDelegate) =>
      oldDelegate.pose != pose || oldDelegate.flame != flame;
}

/// Ash drawn at [height], driven by [pose]. Loads the Cinder flame mark once.
class AshView extends StatefulWidget {
  const AshView({
    super.key,
    required this.pose,
    this.height = 160,
    this.semanticLabel,
  });

  final ValueListenable<AshPose> pose;
  final double height;
  final String? semanticLabel;

  @override
  State<AshView> createState() => _AshViewState();
}

class _AshViewState extends State<AshView> {
  ui.Image? _flame;

  @override
  void initState() {
    super.initState();
    _loadFlame();
  }

  Future<void> _loadFlame() async {
    try {
      final data = await rootBundle.load('assets/brand/cinder-mark.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _flame = frame.image);
    } catch (_) {
      // Ash simply stays without the flame if the image cannot be read.
    }
  }

  @override
  void dispose() {
    _flame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: widget.semanticLabel ?? 'Ash, the Cinder salamander',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.height * kAshAspect, widget.height),
          painter: AshPainter(pose: widget.pose, flame: _flame),
        ),
      ),
    );
  }
}

/// Ash at rest: blinks about every five seconds, breathes, and sways his tail.
/// Shows one still pose when the system asks for reduced motion.
class AshIdle extends StatefulWidget {
  const AshIdle({super.key, this.height = 120});

  final double height;

  @override
  State<AshIdle> createState() => _AshIdleState();
}

class _AshIdleState extends State<AshIdle> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));
  final ValueNotifier<AshPose> _pose = ValueNotifier(const AshPose());

  @override
  void initState() {
    super.initState();
    _controller.addListener(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _pose.value = const AshPose();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  void _tick() {
    final t = _controller.value;
    // A quick blink near the end of each cycle.
    double eye = 1;
    if (t > 0.9 && t < 0.97) {
      final k = (t - 0.9) / 0.07;
      eye = (1 - math.sin(k * math.pi)).clamp(0.0, 1.0);
    }
    _pose.value = AshPose(
      eyeOpen: eye,
      bob: math.sin(t * 2 * math.pi) * 3,
      tailSwing: math.sin(t * 4 * math.pi) * 0.6,
      lookX: math.sin(t * 2 * math.pi) * 0.3,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AshView(pose: _pose, height: widget.height);
}
