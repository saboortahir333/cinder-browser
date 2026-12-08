import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/passphrase_strength.dart';

/// A live read-out of how strong the passphrase being typed in [controller] is.
///
/// The level is always written in words, never colour alone, and announced to
/// screen readers. It is advice drawn from a rough estimate (see
/// `estimatePassphrase`), shown while a passphrase is being *chosen*; it is
/// never used on the unlock screen.
class PassphraseMeter extends StatelessWidget {
  const PassphraseMeter({
    required this.controller,
    required this.palette,
    super.key,
  });

  final TextEditingController controller;
  final BrowserPalette palette;

  /// What the meter says for [text]; split out so it can be tested directly.
  static PassphraseMeterReading read(String text) {
    if (text.isEmpty) {
      return const PassphraseMeterReading(
        segments: 0,
        label: 'Tip',
        advice: 'Four or five unrelated words work well.',
      );
    }
    if (text.length < 12) {
      return PassphraseMeterReading(
        segments: 1,
        label: 'Too short',
        advice: 'Use at least 12 characters (${12 - text.length} more).',
      );
    }
    final strength = estimatePassphrase(text);
    return switch (strength.level) {
      PassphraseLevel.weak => const PassphraseMeterReading(
        segments: 1,
        label: 'Weak',
        advice: 'Too easy to guess. Try four or five unrelated words.',
      ),
      PassphraseLevel.fair => const PassphraseMeterReading(
        segments: 2,
        label: 'Fair',
        advice: 'Acceptable. A couple more words would be stronger.',
      ),
      PassphraseLevel.good => const PassphraseMeterReading(
        segments: 3,
        label: 'Good',
        advice: 'A solid choice.',
      ),
      PassphraseLevel.strong => const PassphraseMeterReading(
        segments: 4,
        label: 'Strong',
        advice: 'Very hard to guess.',
      ),
    };
  }

  Color _segmentColor(int segments) => switch (segments) {
    1 => const Color(0xFFB42318),
    2 => const Color(0xFFB54708),
    _ => const Color(0xFF067647),
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final r = read(value.text);
        final color = _segmentColor(r.segments);
        return Semantics(
          liveRegion: true,
          label: 'Passphrase strength: ${r.label}. ${r.advice}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          key: ValueKey('meter-segment-$i'),
                          height: 4,
                          decoration: BoxDecoration(
                            color: i < r.segments ? color : palette.soft,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${r.label}. ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: r.advice),
                    ],
                  ),
                  style: TextStyle(color: palette.ink, fontSize: 12, height: 1.3),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PassphraseMeterReading {
  const PassphraseMeterReading({
    required this.segments,
    required this.label,
    required this.advice,
  });

  /// How many of the four bar segments are filled (0 = nothing typed yet).
  final int segments;

  final String label;
  final String advice;
}
