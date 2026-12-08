import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// Deletes the cookies and stored data (local storage, IndexedDB, caches,
/// service workers) of one site, through the tab's own in-process DevTools
/// connection. WebView2 offers no per-site clearing through the Flutter
/// plugin, so this is how "Clear cookies and site data" in the site panel
/// works. Nothing listens on the network for it.
class SiteData {
  const SiteData._();

  /// `https://example.com` or `http://localhost:3000`; null for anything that
  /// is not an http(s) page. Default ports are dropped.
  static String? normalizeOrigin(String url) {
    final u = Uri.tryParse(url);
    if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty) return null;
    final defaultPort = (u.scheme == 'https' && u.port == 443) || (u.scheme == 'http' && u.port == 80);
    final port = u.hasPort && !defaultPort ? ':${u.port}' : '';
    return '${u.scheme}://${u.host.toLowerCase()}$port';
  }

  /// Clears [origin] through [transport] (any open tab can clear any origin's
  /// storage; the caller normally passes the tab that is showing the site).
  /// The connection stays open for its owner.
  ///
  /// Returns true only when the engine accepted every step, including each
  /// cookie deletion, so "cleared" is never reported while something survived.
  static Future<bool> clearForOrigin({
    required CdpTransport transport,
    required String origin,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final o = normalizeOrigin(origin);
    if (o == null || !transport.isOpen) return false;
    var timedOut = false;
    try {
      return await _run(transport, o, () => timedOut).timeout(
        timeout,
        onTimeout: () {
          timedOut = true; // stop issuing further calls from the abandoned run
          return false;
        },
      );
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _run(
    CdpTransport cdp,
    String origin,
    bool Function() abandoned,
  ) async {
    await cdp.send('Storage.clearDataForOrigin', {
      'origin': origin,
      'storageTypes': 'all',
    });

    // Cookies explicitly, so none that apply to this address survive.
    if (abandoned()) return false;
    final cookies = await cdp.send('Network.getCookies', {
      'urls': [origin],
    });
    var allDeleted = true;
    for (final c in (cookies['cookies'] as List? ?? const [])) {
      if (abandoned()) return false;
      if (c is Map && c['name'] is String && c['domain'] is String) {
        try {
          await cdp.send('Network.deleteCookies', {
            'name': c['name'],
            'domain': c['domain'],
            'path': c['path'] is String ? c['path'] : '/',
          });
        } catch (_) {
          allDeleted = false; // keep going: delete as many as possible
        }
      }
    }
    return allDeleted;
  }
}
