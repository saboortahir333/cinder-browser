import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';
import 'welcome_page.dart';
import 'welcome_store.dart';

/// Shows the welcome animation once, in front of [child], then reveals it.
class WelcomeGate extends StatefulWidget {
  const WelcomeGate({super.key, required this.store, required this.child});

  final WelcomeStore store;
  final Widget child;

  @override
  State<WelcomeGate> createState() => _WelcomeGateState();
}

enum _Phase { loading, welcome, done }

class _WelcomeGateState extends State<WelcomeGate> {
  _Phase _phase = _Phase.loading;
  bool _revealing = false;

  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    final seen = await widget.store.hasSeen();
    if (!mounted) return;
    setState(() => _phase = seen ? _Phase.done : _Phase.welcome);
  }

  void _revealStarted() {
    if (!mounted || _revealing) return;
    // The browser is built only now, so it never competes with the animation.
    setState(() => _revealing = true);
  }

  void _finished() {
    if (!mounted || _phase == _Phase.done) return;
    unawaited(widget.store.markSeen());
    setState(() => _phase = _Phase.done);
  }

  @override
  Widget build(BuildContext context) {
    switch (_phase) {
      case _Phase.loading:
        return const ColoredBox(color: EmberColors.ground);
      case _Phase.done:
        return widget.child;
      case _Phase.welcome:
        return Stack(
          fit: StackFit.expand,
          children: [
            if (_revealing) widget.child,
            WelcomePage(onRevealStart: _revealStarted, onFinished: _finished),
          ],
        );
    }
  }
}
