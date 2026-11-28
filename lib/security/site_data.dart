import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Deletes the cookies and stored data (local storage, IndexedDB, caches,
/// service workers) of one site, through the engine's own loopback DevTools
/// port (the same one the request filter uses). WebView2 offers no per-site
/// clearing through the Flutter plugin, so this is how "Clear cookies and site
/// data" in the site panel works.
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

  /// Returns true when the engine accepted the request.
  static Future<bool> clearForOrigin({
    required int port,
    required String origin,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final o = normalizeOrigin(origin);
    if (o == null || port <= 0) return false;
    try {
      return await _run(port, o).timeout(timeout, onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _run(int port, String origin) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    WebSocket? ws;
    try {
      final req = await http.getUrl(Uri.parse('http://127.0.0.1:$port/json/version'));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final wsUrl = (jsonDecode(body) as Map)['webSocketDebuggerUrl'];
      if (wsUrl is! String) return false;
      final u = Uri.parse(wsUrl);
      // Only ever our own loopback endpoint.
      if (u.host != '127.0.0.1' && u.host != 'localhost') return false;

      ws = await WebSocket.connect(wsUrl);
      final conn = _Conn(ws);

      final targets = await conn.send('Target.getTargets');
      final pages = <Map>[
        for (final t in (targets['targetInfos'] as List? ?? const []))
          if (t is Map && t['type'] == 'page' && !'${t['url']}'.startsWith('devtools://')) t,
      ];
      if (pages.isEmpty) return false;
      // Any page can clear any origin's storage; prefer the site's own tab.
      final page = pages.firstWhere(
        (t) => normalizeOrigin('${t['url']}') == origin,
        orElse: () => pages.first,
      );
      final attached = await conn.send('Target.attachToTarget', {
        'targetId': page['targetId'],
        'flatten': true,
      });
      final session = attached['sessionId'];
      if (session is! String) return false;

      final cleared = await conn.send('Storage.clearDataForOrigin', {
        'origin': origin,
        'storageTypes': 'all',
      }, session);
      if (cleared.containsKey('error')) return false;

      // Cookies explicitly, so none that apply to this address survive.
      final cookies = await conn.send('Network.getCookies', {
        'urls': [origin],
      }, session);
      for (final c in (cookies['cookies'] as List? ?? const [])) {
        if (c is Map && c['name'] is String && c['domain'] is String) {
          await conn.send('Network.deleteCookies', {
            'name': c['name'],
            'domain': c['domain'],
            'path': c['path'] is String ? c['path'] : '/',
          }, session);
        }
      }
      await conn.send('Target.detachFromTarget', {'sessionId': session});
      return true;
    } finally {
      await ws?.close();
      http.close(force: true);
    }
  }
}

/// Minimal request/response wrapper over the DevTools socket.
class _Conn {
  _Conn(this._ws) {
    _ws.listen((data) {
      if (data is! String) return;
      Map<String, dynamic> m;
      try {
        m = jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
      final id = m['id'];
      if (id is! int) return;
      final c = _pending.remove(id);
      if (c == null || c.isCompleted) return;
      if (m['error'] != null) {
        c.complete({'error': m['error']});
      } else {
        final r = m['result'];
        c.complete(r is Map<String, dynamic> ? r : const {});
      }
    }, onDone: _failAll, onError: (_) => _failAll());
  }

  final WebSocket _ws;
  int _next = 0;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};

  void _failAll() {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete({'error': 'closed'});
    }
    _pending.clear();
  }

  Future<Map<String, dynamic>> send(String method, [Map<String, dynamic>? params, String? session]) {
    final id = ++_next;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _ws.add(jsonEncode({
      'id': id,
      'method': method,
      'params': ?params,
      'sessionId': ?session,
    }));
    return c.future;
  }
}
