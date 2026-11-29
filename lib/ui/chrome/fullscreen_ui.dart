import 'package:flutter/material.dart';

/// A thin strip along the top of the window in browser full screen: pointing
/// at it brings the toolbar back. It does not take clicks or scrolling from
/// the page under it (the pointer still reaches the page).
class TopEdgeReveal extends StatelessWidget {
  const TopEdgeReveal({super.key, required this.onReveal});

  final VoidCallback onReveal;

  /// Tall enough to hit by moving the pointer to the top of the screen.
  static const double height = 6;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: MouseRegion(
        // Not opaque: pages and other regions underneath still see the pointer.
        opaque: false,
        onEnter: (_) => onReveal(),
        onHover: (_) => onReveal(),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// The short "Press F11 to exit full screen" note. Plain, solid and
/// non-interactive: it never takes a click from the page.
class FullscreenHintNote extends StatelessWidget {
  const FullscreenHintNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 36),
          child: Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xE6101014),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
