import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// A browser-level DevTools websocket to a real Chromium (headless Chrome in
/// the tests). Test-only: the app itself never opens a DevTools socket, it
/// talks to its webviews in-process (see `NativeCdpTransport`).
class CdpConnection implements CdpTransport {
  CdpConnection._(this._ws) {
    _ws.listen(_onMessage, onDone: _onDone, onError: (_) => _onDone());
  }

  final WebSocket _ws;
  int _nextId = 0;
  bool _closed = false;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final StreamController<CdpEvent> _events = StreamController.broadcast();

  /// Connects to the browser endpoint on loopback [port], or returns null.
  static Future<CdpConnection?> connect(int port) async {
    if (port <= 0) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port/json/version'),
      );
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final wsUrl = (jsonDecode(body) as Map)['webSocketDebuggerUrl'];
      if (wsUrl is! String) return null;
      return CdpConnection._(await WebSocket.connect(wsUrl));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  bool get isOpen => !_closed;

  @override
  Stream<CdpEvent> get events => _events.stream;

  @override
  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]) {
    if (_closed) return Future.error(StateError('DevTools connection closed'));
    final id = ++_nextId;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _ws.add(
      jsonEncode({
        'id': id,
        'method': method,
        'params': ?params,
        'sessionId': ?sessionId,
      }),
    );
    return c.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('$method timed out');
      },
    );
  }

  void _onMessage(dynamic data) {
    if (data is! String || data.length > 32 * 1024 * 1024) return;
    Map<String, dynamic> m;
    try {
      m = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final id = m['id'];
    if (id is int) {
      final c = _pending.remove(id);
      if (c == null || c.isCompleted) return;
      final error = m['error'];
      if (error is Map) {
        c.completeError(CdpException('#$id', '${error['message']}'));
      } else {
        final r = m['result'];
        c.complete(r is Map<String, dynamic> ? r : const {});
      }
      return;
    }
    final method = m['method'];
    final params = m['params'];
    if (method is String) {
      _events.add(
        CdpEvent(
          method,
          params is Map<String, dynamic> ? params : const {},
          m['sessionId'] as String?,
        ),
      );
    }
  }

  void _onDone() {
    _closed = true;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('connection closed'));
    }
    _pending.clear();
    if (!_events.isClosed) unawaited(_events.close());
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _ws.close();
  }
}
