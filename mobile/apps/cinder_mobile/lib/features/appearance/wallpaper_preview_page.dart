import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/wallpaper_catalog.dart';
import 'wallpaper_view.dart';

/// Full-screen preview of one wallpaper, with a button to use it.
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
            icon: const Icon(Icons.arrow_back),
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
