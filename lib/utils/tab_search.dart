/// Finding an open tab by what you remember of it (Ctrl+Shift+A).
///
/// Pure logic, no widgets: the dialog in `lib/ui/tabs/tab_search_dialog.dart`
/// shows what [searchTabs] returns. Nothing here is stored or sent anywhere; the
/// query only ever lives in the dialog.
library;

/// One open tab, as the search sees it.
class TabSearchEntry {
  const TabSearchEntry({
    required this.id,
    required this.title,
    required this.url,
    required this.lastActive,
    this.pinned = false,
    this.sleeping = false,
    this.current = false,
    this.groupName,
  });

  final String id;
  final String title;
  final String url;

  /// When the tab was last in front (for "most recent first").
  final DateTime lastActive;
  final bool pinned;

  /// Its page is not loaded (memory saver); selecting it wakes it.
  final bool sleeping;

  /// The tab in front right now.
  final bool current;

  /// Name of the tab group it is in, if it has one.
  final String? groupName;

  /// The site's name without `www.`, or '' for pages with no host
  /// (`about:blank`, a new tab, local files).
  String get host {
    final h = Uri.tryParse(url)?.host ?? '';
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  /// What to show as the title: the page title, else the site, else "New tab".
  String get displayTitle {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    if (url.trim().isEmpty) return 'New tab';
    return host.isNotEmpty ? host : url.trim();
  }

  /// The address without `https://` and a trailing slash, for the second line.
  String get displayUrl {
    var u = url.trim();
    u = u.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    if (u.startsWith('www.')) u = u.substring(4);
    if (u.endsWith('/')) u = u.substring(0, u.length - 1);
    return u;
  }
}

/// The tabs that match [query], best first.
///
/// * An empty (or blank) query returns every tab, most recently used first.
/// * Otherwise the query is split into words and **every** word must be found,
///   in any order, in the title, the site name, the address or the group name,
///   ignoring case. So "git issues" finds "Issues · acme/app" on github.com.
/// * A word that starts the title or one of its words ranks above one found in
///   the middle, which ranks above one found only in the address.
/// * Ties keep the most recently used tab first, then the strip order.
///
/// The input list is not changed.
List<TabSearchEntry> searchTabs(List<TabSearchEntry> tabs, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map(_normalizeWord)
      .where((w) => w.isNotEmpty)
      .toList();

  final scored = <(TabSearchEntry, int, int)>[]; // entry, score, strip order
  for (var i = 0; i < tabs.length; i++) {
    final tab = tabs[i];
    if (words.isEmpty) {
      scored.add((tab, 0, i));
      continue;
    }
    final score = _score(tab, words);
    if (score > 0) scored.add((tab, score, i));
  }

  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    final byRecent = b.$1.lastActive.compareTo(a.$1.lastActive);
    if (byRecent != 0) return byRecent;
    return a.$3.compareTo(b.$3);
  });
  return [for (final s in scored) s.$1];
}

/// A pasted address still matches: drop a leading `https://` and `www.` and a
/// trailing `/`, which the shown address leaves out too.
String _normalizeWord(String word) {
  var w = word.replaceFirst(RegExp(r'^https?://'), '');
  if (w.startsWith('www.') && w.length > 4) w = w.substring(4);
  if (w.endsWith('/')) w = w.substring(0, w.length - 1);
  return w;
}

/// 0 when any word is missing, else the sum of how well each word matched.
int _score(TabSearchEntry tab, List<String> words) {
  final title = tab.displayTitle.toLowerCase();
  final titleWords = title.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true));
  final host = tab.host.toLowerCase();
  final url = tab.displayUrl.toLowerCase();
  final group = tab.groupName?.toLowerCase() ?? '';

  var total = 0;
  for (final word in words) {
    var best = 0;
    if (title.startsWith(word)) {
      best = 6;
    } else if (titleWords.any((t) => t.startsWith(word))) {
      best = 5;
    } else if (title.contains(word)) {
      best = 3;
    }
    if (host.startsWith(word)) {
      best = best < 4 ? 4 : best;
    } else if (host.contains(word)) {
      best = best < 3 ? 3 : best;
    } else if (url.contains(word)) {
      best = best < 1 ? 1 : best;
    }
    if (group.contains(word)) {
      best = best < 2 ? 2 : best;
    }
    if (best == 0) return 0; // every word must be found
    total += best;
  }
  return total;
}
