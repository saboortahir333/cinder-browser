import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:saboor_browser/security/request_policy.dart';

/// The real site icons shown in tabs, tiles and bookmarks.
///
/// How it works: after a page loads, the page is asked which icon it declares
/// (`<link rel="icon">`, falling back to `/favicon.ico`), and that one file is
/// fetched from the site itself. No third-party icon service is ever used, so
/// nothing about your browsing leaves for anyone but the site you visited.
/// Icons are kept in memory only.
class FaviconService extends ChangeNotifier {
  FaviconService._();

  static final FaviconService instance = FaviconService._();

  /// Test hook: replaces the network fetch.
  @visibleForTesting
  Future<Uint8List?> Function(Uri uri, {required bool allowLocal})? fetchOverride;

  static const int maxBytes = 200 * 1024;
  static const int maxHosts = 300;

  /// Script that returns the best declared raster icon URL for the page.
  /// SVG icons are skipped (the image decoder cannot draw them).
  static const String pickIconScript = r'''
(function () {
  var best = null, bestScore = -1;
  var links = document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"], link[rel="shortcut icon"]');
  for (var i = 0; i < links.length; i++) {
    var l = links[i], h = l.href;
    if (!h) continue;
    if (/svg/.test(l.type || '') || /\.svg(\?|$)/i.test(h)) continue;
    var m = ((l.sizes && l.sizes.value) || '').match(/(\d+)x(\d+)/);
    var sz = m ? parseInt(m[1], 10) : 0;
    var score = sz > 0 ? (sz >= 16 && sz <= 96 ? 100 - Math.abs(32 - sz) : 40 - Math.min(30, Math.abs(sz - 32) / 8)) : 45;
    if (score > bestScore) { bestScore = score; best = h; }
  }
  return best || (location.origin + '/favicon.ico');
})()
''';

  final Map<String, Uint8List?> _byHost = {};
  final Set<String> _inFlight = {};
  final Map<String, int> _misses = {};

  /// Normalised key for a host ("www." removed, lower case).
  static String keyFor(String host) =>
      host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');

  Uint8List? iconFor(String host) => _byHost[keyFor(host)];

  /// Picks the icon URL from a script result (which may arrive JSON-quoted).
  /// Returns null unless it is an http(s) URL that is safe to fetch.
  static Uri? parseIconUrl(Object? scriptResult, {required Uri pageUri}) {
    var s = scriptResult?.toString().trim() ?? '';
    if (s.startsWith('"')) {
      try {
        final d = jsonDecode(s);
        if (d is String) s = d;
      } catch (_) {}
    }
    if (s.isEmpty || s.length > 2048 || s == 'null') return null;
    final u = Uri.tryParse(s);
    if (u == null || (u.scheme != 'https' && u.scheme != 'http') || u.host.isEmpty) {
      return null;
    }
    if (u.userInfo.isNotEmpty) return null;
    // A page must not make the browser reach into the user's own network.
    final pageLocal = RequestPolicy.isLocalHost(pageUri.host);
    if (!pageLocal && RequestPolicy.isLocalHost(u.host)) return null;
    // A secure page never gets its icon over plain HTTP.
    if (pageUri.scheme == 'https' && u.scheme == 'http') {
      return Uri(
        scheme: 'https',
        host: u.host,
        port: u.hasPort && u.port != 80 ? u.port : null,
        path: u.path,
        query: u.hasQuery ? u.query : null,
      );
    }
    return u;
  }

  /// Looks up and stores the icon of the page the tab is showing.
  Future<void> refresh({
    required String pageUrl,
    required Future<Object?> Function(String script) runScript,
  }) async {
    final page = Uri.tryParse(pageUrl);
    if (page == null || (page.scheme != 'https' && page.scheme != 'http') || page.host.isEmpty) {
      return;
    }
    final key = keyFor(page.host);
    if (_byHost[key] != null || _inFlight.contains(key) || (_misses[key] ?? 0) >= 2) return;
    _inFlight.add(key);
    try {
      Object? declared;
      try {
        declared = await runScript(pickIconScript);
      } catch (_) {}
      final uri =
          parseIconUrl(declared, pageUri: page) ??
          Uri(scheme: page.scheme, host: page.host, port: page.hasPort ? page.port : null, path: '/favicon.ico');
      final bytes = await _fetch(uri, allowLocal: RequestPolicy.isLocalHost(page.host));
      if (bytes == null) {
        _misses[key] = (_misses[key] ?? 0) + 1; // give up after two misses
        return;
      }
      if (_byHost.length >= maxHosts) _byHost.remove(_byHost.keys.first);
      _byHost[key] = bytes;
      notifyListeners();
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<Uint8List?> _fetch(Uri uri, {required bool allowLocal}) async {
    final override = fetchOverride;
    if (override != null) return override(uri, allowLocal: allowLocal);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..autoUncompress = true;
    try {
      var current = uri;
      for (var hop = 0; hop < 4; hop++) {
        if (!allowLocal && RequestPolicy.isLocalHost(current.host)) return null;
        final req = await client.getUrl(current).timeout(const Duration(seconds: 4));
        req.followRedirects = false;
        req.headers.set('Accept', 'image/*');
        req.headers.set('User-Agent', 'CinderBrowser');
        final res = await req.close().timeout(const Duration(seconds: 5));
        if (res.isRedirect) {
          final loc = res.headers.value('location');
          await res.drain<void>();
          final next = loc == null ? null : current.resolve(loc);
          if (next == null || (next.scheme != 'https' && next.scheme != 'http')) return null;
          // Never follow a redirect from HTTPS down to HTTP.
          if (current.scheme == 'https' && next.scheme == 'http') return null;
          current = next;
          continue;
        }
        if (res.statusCode != 200) {
          await res.drain<void>();
          return null;
        }
        final type = res.headers.contentType?.mimeType ?? '';
        if (!type.startsWith('image/') || type.contains('svg')) {
          // Some servers send icons as application/octet-stream; accept only
          // when the bytes really look like an image (checked below).
          if (type != 'application/octet-stream' && type != 'application/x-icon') {
            await res.drain<void>();
            return null;
          }
        }
        final out = BytesBuilder(copy: false);
        await for (final chunk in res) {
          out.add(chunk);
          if (out.length > maxBytes) return null;
        }
        final bytes = out.takeBytes();
        return looksLikeImage(bytes) ? bytes : null;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// ICO, PNG, JPEG, GIF or WebP by magic number.
  static bool looksLikeImage(Uint8List b) {
    if (b.length < 12) return false;
    bool starts(List<int> sig) {
      for (var i = 0; i < sig.length; i++) {
        if (b[i] != sig[i]) return false;
      }
      return true;
    }

    return starts(const [0, 0, 1, 0]) || // ICO
        starts(const [0x89, 0x50, 0x4E, 0x47]) || // PNG
        starts(const [0xFF, 0xD8, 0xFF]) || // JPEG
        starts(const [0x47, 0x49, 0x46, 0x38]) || // GIF
        (starts(const [0x52, 0x49, 0x46, 0x46]) &&
            b[8] == 0x57 &&
            b[9] == 0x45 &&
            b[10] == 0x42 &&
            b[11] == 0x50); // WebP
  }

  void clear() {
    _byHost.clear();
    _misses.clear();
    notifyListeners();
  }
}
