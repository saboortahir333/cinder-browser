import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show A11yFocus;

/// The surface behind a main screen (History, Bookmarks, Downloads): a rounded
/// panel in the palette's chrome colour with a faint accent glow and a hairline
/// edge. Drawn flat on purpose: no BackdropFilter and no large blurred shadow
/// (docs/performance.md), so it costs the same as any other rounded box. It is
/// nearly opaque for that reason; blur is what made a see-through panel legible.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    super.key,
    required this.palette,
    required this.child,
    this.maxWidth = 780,
    this.maxHeight = 600,
  });

  final BrowserPalette palette;
  final Widget child;
  final double maxWidth;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final dark = palette.isDark;
    // High-contrast themes stay solid: transparency would hurt legibility.
    final solid = palette.id.startsWith('high-contrast');
    final radius = BorderRadius.circular(28);
    final edge = (dark ? Colors.white : Colors.black).withValues(
      alpha: solid ? 1 : (dark ? 0.16 : 0.10),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
      child: Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: edge),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.chrome.withValues(alpha: solid ? 1 : (dark ? 0.96 : 0.97)),
                  palette.chrome.withValues(alpha: solid ? 1 : (dark ? 0.92 : 0.94)),
                ],
              ),
            ),
            child: Stack(
              children: [
                if (!solid)
                  Positioned(
                    top: -110,
                    right: -80,
                    child: IgnorePointer(
                      child: Container(
                        width: 360,
                        height: 360,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              palette.accent.withValues(alpha: dark ? 0.22 : 0.16),
                              palette.accent.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The top of a main screen: an accent icon tile, a bold title, a one-line
/// description, optional [actions] and a Close button.
class ScreenHeader extends StatelessWidget {
  /// White on most accents; black where white would fall under 3:1 against the
  /// tile (a bright accent such as the high-contrast theme's).
  static Color iconColorFor(BrowserPalette p) {
    final ends = [p.accent.withValues(alpha: 0.95), Color.lerp(p.accent, Colors.black, 0.28)!];
    double worst(Color c) => ends.map((e) => contrastRatio(c, e)).reduce((a, b) => a < b ? a : b);
    return worst(Colors.white) >= worst(Colors.black) ? Colors.white : Colors.black;
  }

  const ScreenHeader({
    super.key,
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actions = const [],
    required this.onClose,
  });

  final BrowserPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> actions;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.accent.withValues(alpha: 0.95),
                  Color.lerp(p.accent, Colors.black, 0.28)!,
                ],
              ),
            ),
            child: Icon(icon, color: iconColorFor(p), size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          ...actions,
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Close',
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: p.muted),
          ),
        ],
      ),
    );
  }
}

/// One entry in a main screen's list: a [leading] widget, a title and a
/// subtitle (each on one line), an optional [trailing] widget (a button of its
/// own) and a hover tint. The title, subtitle and leading area is the target
/// for [onTap]; it is focusable and spoken as one button.
class ScreenListRow extends StatefulWidget {
  const ScreenListRow({
    super.key,
    required this.palette,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  final BrowserPalette palette;
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  State<ScreenListRow> createState() => _ScreenListRowState();
}

class _ScreenListRowState extends State<ScreenListRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: BoxDecoration(
          color: _hover ? p.ink.withValues(alpha: 0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: A11yFocus(
                label: widget.subtitle.isEmpty
                    ? widget.title
                    : '${widget.title}, ${widget.subtitle}',
                focusColor: p.accent,
                radius: 12,
                onActivate: widget.onTap,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          widget.leading,
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.ink,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (widget.subtitle.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      widget.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.muted, fontSize: 11.5),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.trailing != null) widget.trailing!,
          ],
        ),
      ),
    );
  }
}
