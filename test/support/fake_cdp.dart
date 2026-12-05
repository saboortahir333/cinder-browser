import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// One recorded DevTools call.
class Call {
  Call(this.method, this.params, this.session);
  final String method;
  final Map<String, dynamic>? params;
  final String? session;
}

/// An in-memory stand-in for the browser engine's DevTools connection.
///
/// It reports one real page target ("T1", url `https://x.test/`) plus Cinder's
/// own DevTools frontend (which must be ignored), and answers a `window.name`
/// probe with the marker for tab id `tab1`.
class FakeCdp implements CdpTransport {
  final calls = <Call>[];
  final _events = StreamController<CdpEvent>.broadcast();
  bool hasTarget = true;
  bool open = true;
  int _sessions = 0;

  Iterable<Call> of(String method) => calls.where((c) => c.method == method);

  String get screencastSession => of('Page.startScreencast').last.session!;

  void emit(String method, Map<String, dynamic> params, {String? session}) =>
      _events.add(CdpEvent(method, params, session));

  @override
  Future<Map<String, dynamic>> send(
    String method, [
    Map<String, dynamic>? params,
    String? sessionId,
  ]) async {
    calls.add(Call(method, params, sessionId));
    switch (method) {
      case 'Target.getTargets':
        return {
          'targetInfos': hasTarget
              ? [
                  {'targetId': 'T1', 'type': 'page', 'url': 'https://x.test/'},
                  {
                    'targetId': 'DT',
                    'type': 'page',
                    'url': 'devtools://devtools/x',
                  },
                ]
              : <Object>[],
        };
      case 'Target.getTargetInfo':
        return hasTarget ? {'targetInfo': {}} : {};
      case 'Target.attachToTarget':
        return {'sessionId': 'S${++_sessions}'};
      case 'Runtime.evaluate':
        return {
          'result': {'value': 'cinder-tab:tab1'},
        };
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
  Future<void> close() async => open = false;
}
