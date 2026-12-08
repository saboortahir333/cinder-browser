import 'package:saboor_browser/rendering/cdp_connection.dart';

/// Makes a flat DevTools session on one page of a real Chromium look like what
/// WebView2's in-process bridge gives the app: a connection to that page alone.
///
/// Calls without a session id go to the page's own session, and events from the
/// page's own session come out without one ("the default session of the top
/// page"). Child sessions (frames in other processes, workers) keep their ids.
/// That is the contract the app's shield and compatibility renderer rely on, so
/// testing against it exercises the real engine's behaviour for those calls.
class PageScopedCdp implements CdpTransport {
  PageScopedCdp(this._inner, this._pageSession);

  final CdpTransport _inner;
  final String _pageSession;

  @override
  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]) => _inner.send(method, params, sessionId ?? _pageSession);

  @override
  Stream<CdpEvent> get events => _inner.events.map(
    (e) => e.sessionId == _pageSession ? CdpEvent(e.method, e.params, null) : e,
  );

  @override
  bool get isOpen => _inner.isOpen;

  /// The browser connection is shared by the test; closing a page scope leaves
  /// it open.
  @override
  Future<void> close() async {}
}
