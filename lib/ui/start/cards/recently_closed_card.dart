import 'package:flutter/material.dart';

import 'package:saboor_browser/browser/session_model.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show SiteGlyph;
import 'package:saboor_browser/ui/start/cards/card_row.dart';
import 'package:saboor_browser/ui/start/cards/home_card.dart';

/// The last few tabs you closed, newest first. Tapping one reopens it.
class RecentlyClosedCard extends StatelessWidget {
  const RecentlyClosedCard({
    super.key,
    required this.tabs,
    required this.onReopen,
    this.onHide,
  });

  /// Most recent first, as [ClosedTabStack.items] returns them.
  final List<TabSnapshot> tabs;
  final void Function(TabSnapshot tab) onReopen;
  final VoidCallback? onHide;

  static const int maxShown = 4;

  static String _hostOf(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.replaceFirst(RegExp(r'^www\.'), '');
  }

  @override
  Widget build(BuildContext context) {
    return HomeCard(
      title: 'Recently closed',
      onHide: onHide,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in tabs.take(maxShown))
            CardRow(
              semanticLabel:
                  'Reopen ${t.title.isEmpty ? _hostOf(t.url) : t.title}',
              title: t.title.isEmpty ? _hostOf(t.url) : t.title,
              subtitle: _hostOf(t.url),
              leading: SiteGlyph(host: _hostOf(t.url), size: 20),
              trailing: const Icon(
                Icons.restore_rounded,
                size: 18,
                color: Color(0xB3FFFFFF),
              ),
              onTap: () => onReopen(t),
            ),
        ],
      ),
    );
  }
}
