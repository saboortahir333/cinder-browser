import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';

/// The shared scaffold for every secondary screen: a rounded back chip, the
/// title in Bricolage Grotesque, optional actions, and an optional bottom
/// widget (for example a tab bar) under the header.
class CinderPage extends StatelessWidget {
  const CinderPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottom,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Back',
                    child: Material(
                      color: scheme.surfaceContainerHighest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(CinderRadii.chip),
                        side: BorderSide(color: scheme.outlineVariant),
                      ),
                      child: InkWell(
                        customBorder: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(CinderRadii.chip),
                        ),
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(Icons.arrow_back_rounded),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: CinderFonts.display,
                        fontWeight: FontWeight.w700,
                        fontSize: 26,
                        height: 1.15,
                        letterSpacing: -0.4,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
            ?bottom,
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// A rounded card with a hairline border, used to group settings.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A Material (not a plain DecoratedBox) so list tiles and switches inside
    // can paint their ink on top of the card's background.
    return Material(
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CinderRadii.card),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              Text(
                title!,
                style: TextStyle(
                  fontFamily: CinderFonts.display,
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}
