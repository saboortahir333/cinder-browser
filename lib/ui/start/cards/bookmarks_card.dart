import 'package:flutter/material.dart';

import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show SiteGlyph;
import 'package:saboor_browser/ui/start/cards/card_row.dart';
import 'package:saboor_browser/ui/start/cards/home_card.dart';

/// The first few bookmarks, each opening in the current tab. The footer opens
/// the full Bookmarks window.
class BookmarksCard extends StatelessWidget {
  const BookmarksCard({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onOpenAll,
    this.onHide,
  });

  /// Bookmark records as BookmarkService returns them: `{url, title, ...}`.
  final List<Map<String, dynamic>> items;
  final void Function(String url) onOpen;
  final VoidCallback onOpenAll;
  final VoidCallback? onHide;

  static const int maxShown = 6;

  static String _hostOf(String url) => Uri.tryParse(url)?.host ?? '';

  @override
  Widget build(BuildContext context) {
    final shown = <({String url, String title})>[];
    for (final item in items) {
      final url = item['url'];
      if (url is! String || url.isEmpty) continue;
      final title = item['title'];
      shown.add((
        url: url,
        title: title is String && title.trim().isNotEmpty ? title.trim() : url,
      ));
      if (shown.length == maxShown) break;
    }
    return HomeCard(
      title: 'Bookmarks',
      onHide: onHide,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final b in shown)
            CardRow(
              semanticLabel: b.title,
              title: b.title,
              leading: SiteGlyph(host: _hostOf(b.url), size: 20),
              onTap: () => onOpen(b.url),
            ),
          CardRow(
            semanticLabel: 'All bookmarks',
            title: 'All bookmarks',
            leading: const Icon(
              Icons.bookmarks_outlined,
              size: 20,
              color: Color(0xCCFFFFFF),
            ),
            onTap: onOpenAll,
          ),
        ],
      ),
    );
  }
}
