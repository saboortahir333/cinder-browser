import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show ToolbarButton;

/// The shield in the address bar: protection state and how many trackers and
/// ads were blocked on this site since Cinder started (the same per-site count
/// the site panel shows), like the shield in Brave and Firefox.
/// Pressing it opens the site panel, where protection can be changed.
class ShieldButton extends StatelessWidget {
  const ShieldButton({
    super.key,
    required this.palette,
    required this.blocked,
    required this.on,
    required this.onPressed,
  });

  final BrowserPalette palette;

  /// Blocked on the current site since Cinder started.
  final int blocked;

  /// False when protection is off for this page (or not running).
  final bool on;
  final VoidCallback onPressed;

  /// The count as shown on the badge ("99+" above 99); null when there is none.
  static String? badgeFor(int blocked) =>
      blocked <= 0 ? null : (blocked > 99 ? '99+' : '$blocked');

  static String labelFor({required int blocked, required bool on}) {
    if (!on) return 'Protection is off for this site';
    return blocked <= 0
        ? 'Protection on · nothing blocked on this site yet'
        : 'Protection on · $blocked blocked on this site';
  }

  @override
  Widget build(BuildContext context) {
    final label = labelFor(blocked: blocked, on: on);
    return ToolbarButton(
      palette: palette,
      tooltip: label,
      icon: on ? Icons.shield_rounded : Icons.shield_outlined,
      iconWidget: Icon(
        on ? Icons.shield_rounded : Icons.shield_outlined,
        size: 18,
        // Off reads as dimmed: muted, outline only.
        color: on ? palette.accent : palette.muted.withValues(alpha: 0.7),
      ),
      badge: on ? badgeFor(blocked) : null,
      size: 30,
      onPressed: onPressed,
    );
  }
}
