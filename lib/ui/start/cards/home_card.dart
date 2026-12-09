import 'package:flutter/material.dart';

import 'package:saboor_browser/ui/chrome/cinder_menu.dart';
import 'package:saboor_browser/ui/start/start_widgets.dart';

/// The card surface's tint at rest and under the pointer: dark glass, so the
/// light text on it stays readable over any wallpaper, light ones included (a
/// white tint left it near 1:1 on Glacier or Sakura). FrostedSurface draws it as
/// a top-to-bottom gradient from 1.35x to 0.85x of this alpha; the contrast test
/// in test/palette_contrast_test.dart uses these same values.
const Color kHomeCardTint = Color(0xD6151519);
const Color kHomeCardTintHover = Color(0xE0262630);

/// Secondary text on a card (status, host, hint): 80% white clears 4.5:1 on the
/// card surface over every wallpaper.
const Color kHomeCardSubtitle = Color(0xCCFFFFFF);

/// One entry in a card's ⋯ menu.
class HomeCardAction {
  const HomeCardAction({
    required this.label,
    required this.icon,
    required this.onSelected,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onSelected;
  final bool destructive;
}

/// The frame every home-page card shares: a glass surface, a title, a ⋯ menu
/// (the card's own [actions], then "Hide this card" when [onHide] is given) and
/// the card's content. Flat: no blur or shadow, as docs/performance.md requires.
class HomeCard extends StatefulWidget {
  const HomeCard({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.onHide,
    this.width,
    this.onTap,
    this.semanticLabel,
    this.menuTooltip,
  });

  final String title;

  /// Tooltip and screen-reader name of the ⋯ button (default "<title> options").
  final String? menuTooltip;
  final Widget child;
  final List<HomeCardAction> actions;
  final VoidCallback? onHide;
  final double? width;

  /// Makes the whole card clickable (cards with their own tappable rows leave it null).
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<HomeCard> createState() => _HomeCardState();
}

class _HomeCardState extends State<HomeCard> {
  bool _hover = false;

  static const _hideIndex = -1;

  List<CinderMenuEntry<int>> _entries() => [
    for (var i = 0; i < widget.actions.length; i++)
      CinderMenuItem<int>(
        value: i,
        icon: widget.actions[i].icon,
        label: widget.actions[i].label,
        destructive: widget.actions[i].destructive,
      ),
    if (widget.actions.isNotEmpty && widget.onHide != null)
      const CinderMenuDivider<int>(),
    if (widget.onHide != null)
      const CinderMenuItem<int>(
        value: _hideIndex,
        icon: Icons.visibility_off_outlined,
        label: 'Hide this card',
      ),
  ];

  void _onSelected(int value) {
    if (value == _hideIndex) {
      widget.onHide?.call();
    } else {
      widget.actions[value].onSelected();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasMenu = widget.actions.isNotEmpty || widget.onHide != null;
    Widget card = FrostedSurface(
      radius: 20,
      tint: _hover && widget.onTap != null ? kHomeCardTintHover : kHomeCardTint,
      padding: EdgeInsets.fromLTRB(16, 8, hasMenu ? 6 : 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 34,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (hasMenu)
                  CinderMenuButton<int>(
                    tooltip: widget.menuTooltip ?? '${widget.title} options',
                    style: CinderMenuStyle.glass,
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      color: Color(0xCCFFFFFF),
                      size: 20,
                    ),
                    entries: _entries,
                    onSelected: _onSelected,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          widget.child,
        ],
      ),
    );
    if (widget.onTap != null) {
      card = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: card,
        ),
      );
    }
    // One spoken label for the card; the ⋯ button and any rows inside keep
    // their own nodes (explicitChildNodes) so they stay reachable.
    card = Semantics(
      container: true,
      explicitChildNodes: true,
      button: widget.onTap != null,
      label: widget.semanticLabel ?? widget.title,
      onTap: widget.onTap,
      child: card,
    );
    return widget.width == null
        ? card
        : SizedBox(width: widget.width, child: card);
  }
}
