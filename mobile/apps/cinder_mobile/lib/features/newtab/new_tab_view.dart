import 'package:flutter/material.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/theme/cinder_tokens.dart';
import '../../shared/brand/ash.dart';
import '../appearance/wallpaper_view.dart';
import 'quick_links.dart';

/// The start page for a tab that has not opened anything yet: the chosen
/// wallpaper, the Cinder wordmark, a big search pill, six shortcut tiles and
/// Ash keeping an eye on things. Nothing here is saved or personalised.
class NewTabView extends StatelessWidget {
  const NewTabView({super.key, this.onSearchTap, this.onOpenLink});

  /// Called when the search pill is tapped (the browser focuses its address
  /// pill).
  final VoidCallback? onSearchTap;

  /// Called with the address of the tile that was tapped.
  final ValueChanged<Uri>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final wallpaper = appearance.wallpaper;
    final dark = wallpaper.prefersDarkText;
    final textColor = dark ? const Color(0xE6000000) : Colors.white;
    final shadows = dark
        ? const <Shadow>[]
        : const [Shadow(blurRadius: 12, color: Color(0x99000000))];

    return Stack(
      fit: StackFit.expand,
      children: [
        WallpaperView(wallpaper),
        // Soften: fades the picture so the text stays readable on busy photos.
        ColoredBox(
          color: (dark ? Colors.white : Colors.black)
              .withValues(alpha: appearance.soften),
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 120),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 136 < 0
                      ? 0
                      : constraints.maxHeight - 136,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Cinder',
                          style: TextStyle(
                            fontFamily: CinderFonts.display,
                            fontWeight: FontWeight.w700,
                            fontSize: 44,
                            height: 1,
                            letterSpacing: -1,
                            color: textColor,
                            shadows: shadows,
                          ),
                        ),
                        const SizedBox(height: 22),
                        _SearchPill(
                          dark: dark,
                          textColor: textColor,
                          onTap: onSearchTap,
                        ),
                        const SizedBox(height: 28),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 14,
                          runSpacing: 18,
                          children: [
                            for (final link in kQuickLinks)
                              _QuickTile(
                                link: link,
                                textColor: textColor,
                                shadows: shadows,
                                onTap: onOpenLink == null
                                    ? null
                                    : () => onOpenLink!(link.uri),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const Positioned(
          right: 12,
          bottom: 0,
          child: IgnorePointer(child: AshIdle(height: 100)),
        ),
      ],
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.dark,
    required this.textColor,
    required this.onTap,
  });

  final bool dark;
  final Color textColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fill = dark
        ? Colors.white.withValues(alpha: 0.72)
        : Colors.black.withValues(alpha: 0.38);
    final line = dark
        ? Colors.black.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.22);
    return Semantics(
      button: true,
      label: 'Search or type an address',
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: StadiumBorder(side: BorderSide(color: line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.search_rounded,
                      color: textColor.withValues(alpha: 0.85)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Search or type an address',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.link,
    required this.textColor,
    required this.shadows,
    required this.onTap,
  });

  final QuickLink link;
  final Color textColor;
  final List<Shadow> shadows;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open ${link.name}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(CinderRadii.chip),
        onTap: onTap,
        child: SizedBox(
          width: 84,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: link.color,
                  borderRadius: BorderRadius.circular(CinderRadii.chip),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                ),
                child: Text(
                  link.name.characters.first,
                  style: const TextStyle(
                    fontFamily: CinderFonts.display,
                    fontWeight: FontWeight.w700,
                    fontSize: 28,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                link.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: textColor,
                  shadows: shadows,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
