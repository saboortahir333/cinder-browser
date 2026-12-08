import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// One recorded DevTools call.
class Call {
  Call(this.method, this.params, this.session);
  final String method;
  final Map<String, dynamic>? params;
  final String? session;
}

/// An in-memory stand-in for one webview's in-process DevTools connection.
///
/// Like the real bridge it is a connection to a single page: calls carry no
/// session id unless they address a child (a frame in another process). It
/// answers `Target.getTargetInfo` with the page's own target ("T1", url
/// `https://x.test/`), and a few layout calls with fixed values; anything else
/// answers `{}` unless a test scripts it.
class FakeCdp implements CdpTransport {
  final calls = <Call>[];
  final _events = StreamController<CdpEvent>.broadcast();

  /// False makes `Target.getTargetInfo` answer nothing (no page to inspect).
  bool hasTarget = true;
  bool open = true;

  /// Scripted replies by method, checked before the built-in answers.
  final replies = <String, Map<String, dynamic>>{};

  /// Methods that fail with a protocol error.
  final failures = <String>{};

  /// Methods that never answer (a hung page).
  final hangs = <String>{};

  Iterable<Call> of(String method) => calls.where((c) => c.method == method);

  void emit(String method, Map<String, dynamic> params, {String? session}) {
    if (_events.isClosed) return; // a closed connection delivers nothing
    _events.add(CdpEvent(method, params, session));
  }

  @override
  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]) async {
    calls.add(Call(method, params, sessionId));
    if (hangs.contains(method)) return Completer<Map<String, dynamic>>().future;
    if (failures.contains(method)) throw CdpException(method, 'refused');
    final scripted = replies[method];
    if (scripted != null) return scripted;
    switch (method) {
      case 'Target.getTargetInfo':
        return hasTarget
            ? {
                'targetInfo': {
                  'targetId': 'T1',
                  'type': 'page',
                  'url': 'https://x.test/',
                },
              }
            : {};
      case 'Page.getLayoutMetrics':
        return {
          'cssVisualViewport': {'clientWidth': 500.0, 'clientHeight': 250.0},
        };
      default:
        return {};
    }
  }

  @override
  Stream<CdpEvent> get events => _events.stream;
  @override
  bool get isOpen => open;
  @override
  Future<void> close() async {
    open = false;
    // Like the real transports: the event stream ends when the connection does.
    if (!_events.isClosed) await _events.close();
  }
}
