import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../appearance/wallpaper_view.dart';

/// Start page for a tab that has not opened anything yet: the chosen
/// wallpaper with the Cinder wordmark on top. Shortcuts and recent activity
/// arrive with the sync milestone.
class NewTabView extends StatelessWidget {
  const NewTabView({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final wallpaper = appearance.wallpaper;
    final dark = wallpaper.prefersDarkText;
    final textColor = dark ? const Color(0xE6000000) : Colors.white;
    final shadows = dark
        ? const <Shadow>[]
        : const [Shadow(blurRadius: 12, color: Color(0x99000000))];
    final theme = Theme.of(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        WallpaperView(wallpaper),
        // Soften: fades the picture so the text stays readable on busy photos.
        ColoredBox(
          color: (dark ? Colors.white : Colors.black)
              .withValues(alpha: appearance.soften),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Cinder',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: textColor,
                  shadows: shadows,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Search or enter an address',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: textColor.withValues(alpha: 0.85),
                  shadows: shadows,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
