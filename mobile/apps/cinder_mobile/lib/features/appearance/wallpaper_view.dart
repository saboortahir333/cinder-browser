import 'package:flutter/material.dart';

import '../../core/appearance/cinder_wallpapers.dart';
import '../../core/appearance/wallpaper_catalog.dart';

/// Draws a wallpaper to fill its box.
///
/// Photos load in two steps: a small version appears at once, then the HD
/// version sized for this screen fades in over it. Images are kept only in
/// memory, never saved to the phone.
class WallpaperView extends StatelessWidget {
  const WallpaperView(this.wallpaper, {super.key, this.thumbnail = false});

  final Wallpaper wallpaper;

  /// Library grid mode: only the small version of a photo is fetched.
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    return switch (wallpaper.kind) {
      WallpaperKind.painted => CinderWallpaper(wallpaper.spec!),
      WallpaperKind.solid => ColoredBox(
          color: wallpaper.color!,
          child: const SizedBox.expand(),
        ),
      WallpaperKind.photo => _PhotoWallpaper(wallpaper, thumbnail: thumbnail),
    };
  }
}

class _PhotoWallpaper extends StatelessWidget {
  const _PhotoWallpaper(this.wallpaper, {required this.thumbnail});

  final Wallpaper wallpaper;
  final bool thumbnail;

  static const Color _placeholder = Color(0xFF20242B);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : 360.0;
        final height = constraints.hasBoundedHeight ? constraints.maxHeight : 640.0;
        final small = wallpaper.thumbnailUri!.toString();

        final layers = <Widget>[
          Image.network(
            small,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const ColoredBox(color: _placeholder),
            loadingBuilder: (_, child, progress) =>
                progress == null ? child : const ColoredBox(color: _placeholder),
          ),
        ];

        if (!thumbnail) {
          // Sized for this screen, capped so very large phones do not pull
          // more data than they can show.
          final w = (width * dpr).clamp(720, 1440).round();
          final h = (height * dpr).clamp(1280, 3200).round();
          final full = wallpaper.photoUri(width: w, height: h)!.toString();
          layers.add(
            Image.network(
              full,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
              frameBuilder: (context, child, frame, sync) {
                if (sync) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 400),
                  child: child,
                );
              },
            ),
          );
        }

        return Stack(fit: StackFit.expand, children: layers);
      },
    );
  }
}
