import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/wallpaper_catalog.dart';
import '../../core/theme/cinder_tokens.dart';
import 'wallpaper_view.dart';

/// The full-screen preview of one wallpaper, with a button to use it.
class WallpaperPreviewPage extends StatelessWidget {
  const WallpaperPreviewPage({super.key, required this.wallpaper});

  final Wallpaper wallpaper;

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final isCurrent = controller.wallpaper.id == wallpaper.id;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: IconButton.filledTonal(
            tooltip: 'Back',
            style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(CinderRadii.chip),
              ),
            ),
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          WallpaperView(wallpaper),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.center,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xCC000000)],
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      wallpaper.name,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      wallpaper.subtitle,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    if (wallpaper.kind == WallpaperKind.photo) ...[
                      const SizedBox(height: 4),
                      const Text(
                        'Photo from Unsplash',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: EmberColors.ember,
                        foregroundColor: EmberColors.ground,
                        minimumSize: const Size.fromHeight(54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(CinderRadii.chip),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: CinderFonts.ui,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      onPressed: isCurrent
                          ? null
                          : () {
                              controller.setWallpaper(wallpaper);
                              Navigator.of(context).pop();
                            },
                      child: Text(isCurrent ? 'Current wallpaper' : 'Set as wallpaper'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
