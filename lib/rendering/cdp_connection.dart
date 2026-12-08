import 'dart:async';

/// One DevTools-protocol event (a message without an `id`).
class CdpEvent {
  const CdpEvent(this.method, this.params, this.sessionId);

  final String method;
  final Map<String, dynamic> params;
  final String? sessionId;
}

/// A DevTools-protocol error reply.
class CdpException implements Exception {
  CdpException(this.method, this.message);

  final String method;
  final String message;

  @override
  String toString() => 'CdpException($method): $message';
}

/// A DevTools connection, as the request shield, the compatibility renderer,
/// site-data clearing and the memory probe see it. Kept as an interface so it
/// can be faked in tests.
///
/// The app's one implementation is `NativeCdpTransport`, which talks to a
/// single webview in-process through the webview plugin: no network port, no
/// websocket. A call with no [sessionId] goes to the webview's own page;
/// events from the page itself carry a null session id, and child sessions
/// (cross-site frames, workers) carry their own.
abstract class CdpTransport {
  /// Sends [method]; completes with the `result`, or throws [CdpException]
  /// (protocol error) / [TimeoutException] / [StateError] (closed).
  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]);

  Stream<CdpEvent> get events;

  bool get isOpen;

  Future<void> close();
}
