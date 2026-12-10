import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';
import '../../shared/brand/ash.dart';

final ValueNotifier<AshPose> _stillAsh = ValueNotifier(const AshPose());

/// The browser menu: a bottom sheet with Ash on top and four actions.
Future<void> showCinderMenu(
  BuildContext context, {
  required VoidCallback onNewTab,
  required VoidCallback onAccount,
  required VoidCallback onAppearance,
  required VoidCallback onReplayWelcome,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      void run(VoidCallback action) {
        Navigator.of(sheetContext).pop();
        action();
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _AshBanner(),
              const SizedBox(height: 8),
              _MenuRow(
                icon: Icons.add_rounded,
                label: 'New tab',
                onTap: () => run(onNewTab),
              ),
              _MenuRow(
                icon: Icons.person_outline_rounded,
                label: 'Account and sync',
                onTap: () => run(onAccount),
              ),
              _MenuRow(
                icon: Icons.palette_outlined,
                label: 'Themes and wallpapers',
                onTap: () => run(onAppearance),
              ),
              _MenuRow(
                icon: Icons.replay_rounded,
                label: 'Replay welcome',
                onTap: () => run(onReplayWelcome),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _AshBanner extends StatelessWidget {
  const _AshBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(CinderRadii.card),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            AshView(pose: _stillAsh, height: 64),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Ash has your back',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: CinderFonts.display,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Private browsing, with you on every device.',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(CinderRadii.chip),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(CinderRadii.chip),
              ),
              child: Icon(icon, color: scheme.primary, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
