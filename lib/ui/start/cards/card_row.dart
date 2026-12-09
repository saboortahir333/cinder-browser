import 'package:flutter/material.dart';

import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show A11yFocus;
import 'package:saboor_browser/ui/start/cards/home_card.dart' show kHomeCardSubtitle;

/// One clickable line inside a home card: optional leading widget, a title, an
/// optional subtitle and trailing widget, and optionally something under the
/// text (a progress bar). Keyboard focusable and announced as one button.
class CardRow extends StatefulWidget {
  const CardRow({
    super.key,
    required this.semanticLabel,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing,
    this.below,
  });

  final String semanticLabel;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback onTap;

  @override
  State<CardRow> createState() => _CardRowState();
}

class _CardRowState extends State<CardRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return A11yFocus(
      label: widget.semanticLabel,
      focusColor: Colors.white,
      radius: 10,
      onActivate: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: _hover
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            widget.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kHomeCardSubtitle,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      if (widget.below != null) ...[
                        const SizedBox(height: 5),
                        widget.below!,
                      ],
                    ],
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 8),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
