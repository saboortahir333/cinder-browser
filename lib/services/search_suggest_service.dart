import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:saboor_browser/browser/search_engines.dart';

/// Live search suggestions from the user's own search engine, as Chrome and
/// Firefox show while you type.
///
/// Privacy: what is typed in the address bar is sent to the search engine the
/// user chose, so this is switchable (Privacy and security), off in private
/// windows, never sent for text that looks like an address, and only sent
/// after a short pause in typing.
class SearchSuggestService {
  SearchSuggestService({HttpClient? client}) : _client = client;

  final HttpClient? _client;
  final Map<String, List<String>> _cache = {};
  int _generation = 0;

  static const int maxResults = 8;
  static const int maxBytes = 64 * 1024;

  /// Parses `["query", ["s1", "s2"], ...]`. Returns clean, bounded strings.
  static List<String> parse(String body) {
    try {
      final data = jsonDecode(body);
      if (data is List && data.length >= 2 && data[1] is List) {
        final out = <String>[];
        for (final item in data[1] as List) {
          if (item is String) {
            final t = SearchEngine.sanitizeQuery(item);
            if (t.isNotEmpty && t.length <= 200 && !out.contains(t)) out.add(t);
          } else if (item is Map && item['phrase'] is String) {
            final t = SearchEngine.sanitizeQuery(item['phrase'] as String);
            if (t.isNotEmpty && t.length <= 200 && !out.contains(t)) out.add(t);
          }
          if (out.length >= maxResults) break;
        }
        return out;
      }
    } catch (_) {}
    return const [];
  }

  /// Latest-wins: a newer call makes older ones return an empty list.
  Future<List<String>> fetch(SearchEngine engine, String query) async {
    final key = '${engine.id}|${query.toLowerCase()}';
    final cached = _cache[key];
    if (cached != null) return cached;
    final uri = engine.suggestUri(query);
    if (uri == null) return const [];
    final gen = ++_generation;
    final client = _client ?? HttpClient();
    client.connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 2));
      req.headers.set('User-Agent', 'CinderBrowser');
      req.headers.set('Accept', 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return const [];
      }
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) return const [];
      }
      if (gen != _generation) return const [];
      final list = parse(utf8.decode(bytes, allowMalformed: true));
      if (_cache.length > 200) _cache.clear();
      _cache[key] = list;
      return list;
    } catch (_) {
      return const [];
    } finally {
      if (_client == null) client.close(force: true);
    }
  }

  void cancelPending() => _generation++;
}
