import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show PlatformException;
import 'package:saboor_browser/rendering/cdp_connection.dart';

/// One DevTools event as the plugin delivers it: the parameters are still the
/// JSON text the engine produced.
class RawCdpEvent {
  const RawCdpEvent({
    required this.method,
    required this.paramsJson,
    this.sessionId,
  });

  final String method;
  final String paramsJson;
  final String? sessionId;
}

/// What the transport needs from a webview: the plugin's in-process DevTools
/// calls. `WebviewController` provides it (see `WebviewCdpHost`); tests use a
/// fake. No socket is involved anywhere on this path.
abstract class CdpHost {
  /// Runs [method] and completes with the reply's `result` as JSON text.
  /// Completes with a [PlatformException] if the engine refuses or fails.
  Future<String> cdpSend(
    String method,
    String paramsJson, {
    String? sessionId,
  });

  /// Starts delivering [events] (full protocol names such as
  /// `Fetch.requestPaused`) on [cdpEvents].
  Future<void> cdpSubscribe(List<String> events);

  Stream<RawCdpEvent> get cdpEvents;
}

/// A [CdpTransport] for one webview over the plugin channel instead of a
/// loopback DevTools websocket, so nothing has to listen on the network.
///
/// It closes itself when the webview goes away, failing calls still waiting.
class NativeCdpTransport implements CdpTransport {
  NativeCdpTransport._(this._host, this._timeout) {
    _sub = _host.cdpEvents.listen(
      _onRaw,
      onDone: _shutdown,
      onError: (Object _) {},
    );
  }

  /// Connects to [host] and subscribes to [events] before returning, so none
  /// of them can be missed by a caller that sends a command next.
  static Future<NativeCdpTransport> attach(
    CdpHost host,
    List<String> events, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final t = NativeCdpTransport._(host, timeout);
    try {
      if (events.isNotEmpty) await host.cdpSubscribe(events);
    } catch (_) {
      await t.close();
      rethrow;
    }
    return t;
  }

  final CdpHost _host;
  final Duration _timeout;
  late final StreamSubscription<RawCdpEvent> _sub;
  final StreamController<CdpEvent> _events = StreamController.broadcast();
  final Set<Completer<Map<String, dynamic>>> _pending = {};
  bool _closed = false;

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
    final c = Completer<Map<String, dynamic>>();
    _pending.add(c);
    _host
        .cdpSend(method, jsonEncode(params ?? const {}), sessionId: sessionId)
        .then(
          (json) {
            if (c.isCompleted) return;
            try {
              c.complete(_object(json));
            } on FormatException {
              c.completeError(CdpException(method, 'unreadable reply'));
            }
          },
          onError: (Object e) {
            if (c.isCompleted) return;
            c.completeError(
              e is PlatformException
                  ? CdpException(method, e.message ?? e.code)
                  : e,
            );
          },
        );
    return c.future
        .timeout(
          _timeout,
          onTimeout: () {
            _pending.remove(c);
            throw TimeoutException('$method timed out');
          },
        )
        .whenComplete(() => _pending.remove(c));
  }

  /// A JSON object, or an empty map for an empty or non-object reply.
  /// Throws [FormatException] for text that is not JSON at all.
  static Map<String, dynamic> _object(String json) {
    if (json.isEmpty) return const {};
    final v = jsonDecode(json);
    return v is Map<String, dynamic> ? v : const {};
  }

  void _onRaw(RawCdpEvent e) {
    if (_closed || _events.isClosed) return;
    final Map<String, dynamic> params;
    try {
      params = _object(e.paramsJson);
    } on FormatException {
      return; // a damaged event must not take the connection down
    }
    _events.add(CdpEvent(e.method, params, e.sessionId));
  }

  void _shutdown() {
    if (_closed) return;
    _closed = true;
    for (final c in _pending.toList()) {
      if (!c.isCompleted) c.completeError(StateError('connection closed'));
    }
    _pending.clear();
    if (!_events.isClosed) unawaited(_events.close());
  }

  @override
  Future<void> close() async {
    _shutdown();
    await _sub.cancel();
  }
}
