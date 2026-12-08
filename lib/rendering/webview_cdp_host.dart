import 'dart:async';

import 'package:saboor_browser/rendering/native_cdp_transport.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

/// Lets [NativeCdpTransport] drive one [WebviewController] through the
/// plugin's in-process DevTools bridge.
class WebviewCdpHost implements CdpHost {
  WebviewCdpHost(this._controller);

  final WebviewController _controller;

  @override
  Future<String> cdpSend(
    String method,
    String paramsJson, {
    String? sessionId,
  }) => _controller.cdpSend(
    method,
    paramsJson: paramsJson,
    sessionId: sessionId,
  );

  @override
  Future<void> cdpSubscribe(List<String> events) =>
      _controller.cdpSubscribe(events);

  @override
  Stream<RawCdpEvent> get cdpEvents => _controller.cdpEvents.map(
    (e) => RawCdpEvent(
      method: e.method,
      paramsJson: e.paramsJson,
      sessionId: e.sessionId,
    ),
  );
}
