import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';

/// A thin line that burns along the lower edge of the address pill while a
/// page loads. [value] is 0..1; null draws nothing.
class EmberProgressLine extends StatelessWidget {
  const EmberProgressLine({super.key, required this.value, this.height = 2});

  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return const SizedBox.shrink();
    return SizedBox(
      height: height,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          widthFactor: v.clamp(0.02, 1.0).toDouble(),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: const LinearGradient(
                colors: [EmberColors.deep, EmberColors.ember, EmberColors.hot],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
