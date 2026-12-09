import 'dart:convert';

import 'package:saboor_browser/browser/search_engines.dart';
import 'package:saboor_browser/network/native_https.dart';

/// Live search suggestions from the user's own search engine, as Chrome and
/// Firefox show while you type.
///
/// Privacy: what is typed in the address bar is sent to the search engine the
/// user chose, so this is switchable (Privacy and security), off in private
/// windows, never sent for text that looks like an address, and only sent
/// after a short pause in typing.
class SearchSuggestService {
  /// [send] is how the request goes out; tests pass a fake. By default it is
  /// [SecureNetwork], whose TLS offers the post-quantum key exchange (ML-KEM),
  /// which matters here because the request carries what the user is typing.
  SearchSuggestService({Future<NativeHttpsResponse> Function(NativeHttpsRequest)? send})
      : _send = send;

  final Future<NativeHttpsResponse> Function(NativeHttpsRequest)? _send;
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
    try {
      final send = _send ?? SecureNetwork.instance.send;
      final res = await send(NativeHttpsRequest(
        url: uri.toString(),
        headers: const [
          ('User-Agent', 'CinderBrowser'),
          ('Accept', 'application/json'),
        ],
        timeout: const Duration(seconds: 3),
        maxResponseBytes: maxBytes,
        // Opportunistic: an engine without ML-KEM still answers (over a
        // classical key exchange) instead of the suggestions silently vanishing.
        tls13Only: false,
      ));
      if (res.status != 200) return const [];
      if (gen != _generation) return const [];
      final list = parse(utf8.decode(res.body, allowMalformed: true));
      if (_cache.length > 200) _cache.clear();
      _cache[key] = list;
      return list;
    } catch (_) {
      return const [];
    }
  }

  void cancelPending() => _generation++;
}
