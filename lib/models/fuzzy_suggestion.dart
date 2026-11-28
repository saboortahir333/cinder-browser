import 'package:saboor_browser/browser/search_engines.dart';
import 'package:saboor_browser/browser/url_policy.dart';

enum FuzzySuggestionType { bookmark, history, searchHistory, webSearch, url }

class FuzzySuggestion {
  FuzzySuggestion({
    required this.title,
    required this.url,
    required this.type,
    required this.score,
    this.fill,
  });

  final String title;
  final String url;
  final FuzzySuggestionType type;
  final int score;

  /// Text to show in the address bar when this row is highlighted with the
  /// arrow keys (the query for searches, the address for pages).
  final String? fill;

  String get fillText => fill ?? url;
}

class FuzzySearchEngine {
  // Compiled once: building these per candidate per keystroke was the bulk
  // of the cost of typing in the address bar.
  static final RegExp _schemeWww = RegExp(r'^https?://(www\.)?');
  static final RegExp _titleSplit = RegExp(r'[\s\.\-_]+');
  static final RegExp _urlSplit = RegExp(r'[\s\.\-_/\?]+');

  /// Well-known sites so a few letters complete to the real address
  /// (the address-bar behaviour of Chrome and Firefox for new users).
  static const List<(String, String)> popularSites = [
    ('YouTube', 'https://www.youtube.com'),
    ('GitHub', 'https://github.com'),
    ('Google', 'https://www.google.com'),
    ('Gmail', 'https://mail.google.com'),
    ('Google Maps', 'https://maps.google.com'),
    ('Google Drive', 'https://drive.google.com'),
    ('Wikipedia', 'https://www.wikipedia.org'),
    ('Reddit', 'https://www.reddit.com'),
    ('ChatGPT', 'https://chatgpt.com'),
    ('Claude', 'https://claude.ai'),
    ('Stack Overflow', 'https://stackoverflow.com'),
    ('X (Twitter)', 'https://x.com'),
    ('Facebook', 'https://www.facebook.com'),
    ('Instagram', 'https://www.instagram.com'),
    ('LinkedIn', 'https://www.linkedin.com'),
    ('WhatsApp Web', 'https://web.whatsapp.com'),
    ('Telegram', 'https://web.telegram.org'),
    ('TikTok', 'https://www.tiktok.com'),
    ('Pinterest', 'https://www.pinterest.com'),
    ('Twitch', 'https://www.twitch.tv'),
    ('Netflix', 'https://www.netflix.com'),
    ('Fast.com (speed test)', 'https://fast.com'),
    ('Speedtest', 'https://www.speedtest.net'),
    ('Amazon', 'https://www.amazon.com'),
    ('eBay', 'https://www.ebay.com'),
    ('AliExpress', 'https://www.aliexpress.com'),
    ('Daraz', 'https://www.daraz.pk'),
    ('OLX', 'https://www.olx.com.pk'),
    ('PayPal', 'https://www.paypal.com'),
    ('Microsoft', 'https://www.microsoft.com'),
    ('Outlook', 'https://outlook.live.com'),
    ('Office', 'https://www.office.com'),
    ('OneDrive', 'https://onedrive.live.com'),
    ('Bing', 'https://www.bing.com'),
    ('DuckDuckGo', 'https://duckduckgo.com'),
    ('Yahoo', 'https://www.yahoo.com'),
    ('Apple', 'https://www.apple.com'),
    ('Dropbox', 'https://www.dropbox.com'),
    ('Notion', 'https://www.notion.so'),
    ('Figma', 'https://www.figma.com'),
    ('Canva', 'https://www.canva.com'),
    ('Spotify', 'https://open.spotify.com'),
    ('SoundCloud', 'https://soundcloud.com'),
    ('Medium', 'https://medium.com'),
    ('Quora', 'https://www.quora.com'),
    ('BBC News', 'https://www.bbc.com/news'),
    ('CNN', 'https://www.cnn.com'),
    ('Hacker News', 'https://news.ycombinator.com'),
    ('Flutter', 'https://flutter.dev'),
    ('Dart', 'https://dart.dev'),
    ('Rust', 'https://www.rust-lang.org'),
    ('Supabase', 'https://supabase.com'),
    ('npm', 'https://www.npmjs.com'),
    ('MDN Web Docs', 'https://developer.mozilla.org'),
    ('Google Translate', 'https://translate.google.com'),
    ('Zoom', 'https://zoom.us'),
    ('Slack', 'https://slack.com'),
    ('Discord', 'https://discord.com'),
    ('Udemy', 'https://www.udemy.com'),
    ('Coursera', 'https://www.coursera.org'),
  ];

  static List<FuzzySuggestion> getSuggestions({
    required String query,
    required List<Map<String, dynamic>> bookmarks,
    required List<Map<String, dynamic>> history,
    required List<Map<String, dynamic>> searchHistory,
    SearchEngine? engine,
    List<String> remote = const [],
    int limit = 8,
  }) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return [];
    final eng = engine ?? SearchEngines.defaultEngine;

    final results = <FuzzySuggestion>[];
    final seenUrls = <String>{};

    int calculateScore(String text, String targetUrl) {
      final t = text.toLowerCase();
      final u = targetUrl.toLowerCase();
      final cleanUrl = u.replaceAll(_schemeWww, '');

      if (t == clean || u == clean || cleanUrl == clean) return 1000;
      if (t.startsWith(clean) || u.startsWith(clean) || cleanUrl.startsWith(clean)) {
        return 500;
      }

      final words = t.split(_titleSplit);
      for (final w in words) {
        if (w.startsWith(clean)) return 350;
      }

      final urlWords = cleanUrl.split(_urlSplit);
      for (final w in urlWords) {
        if (w.startsWith(clean)) return 300;
      }

      if (t.contains(clean) || u.contains(clean)) return 150;

      if (clean.length >= 2 && _isSubsequence(clean, t)) return 80;
      if (clean.length >= 2 && _isSubsequence(clean, cleanUrl)) return 70;

      return 0;
    }

    // 0. What was typed, always first: an address to visit, or a search.
    final typed = UrlPolicy.resolveOmnibox(query.trim(), eng);
    if (!typed.isBlocked && typed.uri != null) {
      final isSearch = typed.kind == NavKind.search;
      results.add(
        FuzzySuggestion(
          title: isSearch ? 'Search ${eng.name} for "${query.trim()}"' : query.trim(),
          url: typed.url,
          type: isSearch ? FuzzySuggestionType.webSearch : FuzzySuggestionType.url,
          score: 5000,
          fill: query.trim(),
        ),
      );
      seenUrls.add(typed.url.toLowerCase());
    }

    // 1. Bookmarks
    for (final bm in bookmarks) {
      final title = bm['title']?.toString() ?? '';
      final url = bm['url']?.toString() ?? '';
      if (url.isEmpty || seenUrls.contains(url.toLowerCase())) continue;
      final score = calculateScore(title, url);
      if (score > 0) {
        seenUrls.add(url.toLowerCase());
        results.add(
          FuzzySuggestion(
            title: title.isEmpty ? url : title,
            url: url,
            type: FuzzySuggestionType.bookmark,
            score: score + 120,
          ),
        );
      }
    }

    // 2. History
    for (final h in history) {
      final title = h['title']?.toString() ?? '';
      final url = h['url']?.toString() ?? '';
      if (url.isEmpty || seenUrls.contains(url.toLowerCase())) continue;
      final score = calculateScore(title, url);
      if (score > 0) {
        seenUrls.add(url.toLowerCase());
        results.add(
          FuzzySuggestion(
            title: title.isEmpty ? url : title,
            url: url,
            type: FuzzySuggestionType.history,
            score: score + 60,
          ),
        );
      }
    }

    // 3. Past searches
    for (final s in searchHistory) {
      final text = s['query_text']?.toString() ?? '';
      if (text.isEmpty) continue;
      final score = calculateScore(text, text);
      if (score > 0) {
        final targetUrl = eng.buildUri(text).toString();
        if (seenUrls.contains(targetUrl.toLowerCase())) continue;
        seenUrls.add(targetUrl.toLowerCase());
        results.add(
          FuzzySuggestion(
            title: text,
            url: targetUrl,
            type: FuzzySuggestionType.searchHistory,
            score: score + 40,
            fill: text,
          ),
        );
      }
    }

    // 4. Well-known sites
    for (final site in popularSites) {
      final url = site.$2;
      final key = url.toLowerCase();
      // Skip when the user already has this site (bookmark/history).
      if (seenUrls.contains(key) || seenUrls.contains('$key/')) continue;
      final score = calculateScore(site.$1, url);
      if (score > 0) {
        seenUrls.add(key);
        results.add(
          FuzzySuggestion(
            title: site.$1,
            url: url,
            type: FuzzySuggestionType.url,
            score: score + 30,
          ),
        );
      }
    }

    // 5. Live suggestions from the search engine (see SearchSuggestService).
    var rank = 0;
    for (final text in remote) {
      if (text.toLowerCase() == clean) continue;
      final target = eng.buildUri(text).toString();
      if (seenUrls.contains(target.toLowerCase())) continue;
      seenUrls.add(target.toLowerCase());
      results.add(
        FuzzySuggestion(
          title: text,
          url: target,
          type: FuzzySuggestionType.webSearch,
          score: 300 - rank++,
          fill: text,
        ),
      );
    }

    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }

  static bool _isSubsequence(String sub, String str) {
    int i = 0;
    for (int j = 0; j < str.length && i < sub.length; j++) {
      if (sub[i] == str[j]) i++;
    }
    return i == sub.length;
  }
}
