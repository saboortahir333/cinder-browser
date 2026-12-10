import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';
import '../../shared/brand/ash.dart';

/// Cinder's first-launch welcome: Ash wakes up, the flame ignites, the
/// wordmark rises, then the start page is revealed from the flame.
///
/// Timeline (seconds): 0.0 embers, 0.4 Ash rises with closed eyes, 1.2 eyes
/// open and the flame ignites, 2.0 hop and ember burst, 2.7 wordmark and
/// tagline, 3.6 circular reveal. Tapping anywhere (or Back) skips it. With
/// reduced motion Ash stays still and the page ends after 1.5 s.
class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    required this.onFinished,
    this.onRevealStart,
  });

  /// Called once, when the welcome ends or is skipped.
  final VoidCallback onFinished;

  /// Called once, as the circular reveal begins, so the page underneath can
  /// be built just in time.
  final VoidCallback? onRevealStart;

  static const Duration totalDuration = Duration(milliseconds: 4000);
  static const Duration reducedDuration = Duration(milliseconds: 1500);

  /// A route that plays the welcome over the current screen and pops itself.
  static Route<void> route() {
    return PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => WelcomePage(
        onFinished: () {
          final nav = Navigator.of(context);
          if (nav.canPop()) nav.pop();
        },
      ),
    );
  }

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final ValueNotifier<AshPose> _pose = ValueNotifier(const AshPose(
    eyeOpen: 0,
    flame: 0,
    glow: 0,
  ));
  bool _reduced = false;
  bool _started = false;
  bool _revealSignalled = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _controller.addListener(_tick);
    _controller.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduced = MediaQuery.disableAnimationsOf(context);
    _controller.duration =
        _reduced ? WelcomePage.reducedDuration : WelcomePage.totalDuration;
    if (_reduced) {
      _pose.value = const AshPose();
      _revealSignalled = true;
      // Not during build: the gate rebuilds itself in response.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRevealStart?.call();
      });
    }
    _controller.forward();
  }

  double get _sec =>
      _controller.value * WelcomePage.totalDuration.inMilliseconds / 1000;

  void _tick() {
    if (_reduced) return;
    final t = _sec;
    if (!_revealSignalled && t >= 3.6) {
      _revealSignalled = true;
      widget.onRevealStart?.call();
    }
    _pose.value = _poseAt(t);
  }

  static AshPose _poseAt(double t) {
    double span(double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

    final eyes = Curves.easeOut.transform(span(1.2, 1.6));
    final flameT = span(1.2, 1.9);
    final flame = flameT <= 0 ? 0.0 : Curves.easeOutBack.transform(flameT);
    final glow = (0.35 + 0.65 * span(0.4, 1.9)).clamp(0.0, 1.0);

    // The hop at 2.0 s: a small squat, a jump, and a landing squash.
    final k = span(2.0, 2.7);
    var bob = 0.0;
    var squash = 0.0;
    if (k > 0 && k < 1) {
      bob = math.sin(k * math.pi) * 46;
      if (k < 0.18) squash = (k / 0.18) * 0.12;
      if (k > 0.82) squash = ((1 - k) / 0.18) * 0.1;
    }
    final tail = t < 2.0 ? math.sin(t * 2.2) * 0.25 : math.sin((t - 2.0) * 9) * 0.8 * (1 - span(2.0, 3.4));

    return AshPose(
      eyeOpen: eyes,
      bob: bob,
      squash: squash,
      tailSwing: tail,
      flame: flame,
      glow: glow,
    );
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Semantics(
        label: 'Welcome to Cinder',
        container: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _finish,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => _buildFrame(context),
          ),
        ),
      ),
    );
  }

  Widget _buildFrame(BuildContext context) {
    final t = _reduced ? 3.2 : _sec;
    double span(double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

    final rise = Curves.easeOutCubic.transform(_reduced ? 1 : span(0.4, 1.2));
    final wordT = Curves.easeOutCubic.transform(_reduced ? 1 : span(2.7, 3.3));
    final revealT = _reduced ? 0.0 : Curves.easeInOutCubic.transform(span(3.6, 4.0));
    // Reduced motion: a plain crossfade over the last fifth of the 1.5 s.
    final fade = _reduced
        ? Curves.easeIn.transform(((_controller.value - 0.8) / 0.2).clamp(0.0, 1.0))
        : 0.0;

    final theme = Theme.of(context);
    final ink = const Color(0xFFFFF4EC);

    final content = Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: EmberColors.ground),
        CustomPaint(
          painter: _EmbersPainter(
            seconds: _reduced ? 1.0 : _sec,
            burstStart: 2.0,
            animate: !_reduced,
          ),
        ),
        SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(
                opacity: rise,
                child: Transform.translate(
                  offset: Offset(0, (1 - rise) * 70),
                  child: AshView(
                    pose: _pose,
                    height: 220,
                    semanticLabel: 'Ash, the Cinder salamander',
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Opacity(
                opacity: wordT,
                child: Transform.translate(
                  offset: Offset(0, (1 - wordT) * 18),
                  child: Column(
                    children: [
                      Text(
                        'Cinder',
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontFamily: CinderFonts.display,
                          fontWeight: FontWeight.w700,
                          fontSize: 44,
                          height: 1,
                          letterSpacing: -1,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        child: Text(
                          'Private browsing that follows you across devices.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: CinderFonts.ui,
                            fontSize: 15,
                            height: 1.4,
                            color: ink.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton(
                onPressed: _finish,
                style: TextButton.styleFrom(
                  foregroundColor: ink.withValues(alpha: 0.7),
                ),
                child: const Text('Skip'),
              ),
            ),
          ),
        ),
      ],
    );

    if (_reduced) {
      return Opacity(opacity: 1 - fade, child: content);
    }
    if (revealT <= 0) return content;
    return ClipPath(
      clipper: _RevealClipper(progress: revealT, centerFraction: const Offset(0.5, 0.36)),
      child: content,
    );
  }
}

/// Clips away a circle that grows from the flame, revealing what is below.
class _RevealClipper extends CustomClipper<Path> {
  _RevealClipper({required this.progress, required this.centerFraction});

  final double progress;
  final Offset centerFraction;

  @override
  Path getClip(Size size) {
    final center = Offset(size.width * centerFraction.dx, size.height * centerFraction.dy);
    final maxRadius = math.sqrt(size.width * size.width + size.height * size.height);
    final hole = Path()
      ..addOval(Rect.fromCircle(center: center, radius: maxRadius * progress));
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      hole,
    );
  }

  @override
  bool shouldReclip(covariant _RevealClipper old) => old.progress != progress;
}

/// Drifting embers plus the short burst when Ash hops.
class _EmbersPainter extends CustomPainter {
  _EmbersPainter({
    required this.seconds,
    required this.burstStart,
    required this.animate,
  });

  final double seconds;
  final double burstStart;
  final bool animate;

  static final List<_Ember> _embers = _makeEmbers();

  static List<_Ember> _makeEmbers() {
    final rnd = math.Random(7);
    return List.generate(
      40,
      (_) => _Ember(
        x: rnd.nextDouble(),
        speed: 0.05 + rnd.nextDouble() * 0.1,
        phase: rnd.nextDouble(),
        radius: 1 + rnd.nextDouble() * 2.4,
        sway: rnd.nextDouble() * 6.28,
      ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final e in _embers) {
      final y = 1 - ((seconds * e.speed + e.phase) % 1);
      final x = e.x + math.sin(seconds * 0.9 + e.sway) * 0.02;
      final alpha = (math.sin(y * math.pi)).clamp(0.0, 1.0) * 0.8;
      paint.color = Color.lerp(EmberColors.ember, EmberColors.hot, e.phase)!
          .withValues(alpha: alpha);
      canvas.drawCircle(Offset(x * size.width, y * size.height), e.radius, paint);
    }
    if (!animate) return;
    final b = seconds - burstStart;
    if (b <= 0 || b > 0.9) return;
    final k = b / 0.9;
    final origin = Offset(size.width / 2, size.height * 0.36);
    final rnd = math.Random(11);
    for (var i = 0; i < 26; i++) {
      final angle = rnd.nextDouble() * math.pi * 2;
      final dist = (40 + rnd.nextDouble() * 150) * Curves.easeOutCubic.transform(k);
      final p = origin + Offset(math.cos(angle), math.sin(angle) - 0.4) * dist;
      paint.color = Color.lerp(EmberColors.hot, EmberColors.deep, k)!
          .withValues(alpha: (1 - k) * 0.9);
      canvas.drawCircle(p, 2.2 * (1 - k * 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EmbersPainter old) => old.seconds != seconds;
}

class _Ember {
  const _Ember({
    required this.x,
    required this.speed,
    required this.phase,
    required this.radius,
    required this.sway,
  });

  final double x;
  final double speed;
  final double phase;
  final double radius;
  final double sway;
}
