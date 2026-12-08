import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show VoidCallback;

import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/security/request_policy.dart';

/// The DevTools events a shield needs. The webview's transport subscribes to
/// them when it attaches (and the native bridge's allow-list permits exactly
/// these), so a shield can start without a further subscribe step.
const List<String> kShieldEvents = [
  'Fetch.requestPaused',
  'Target.attachedToTarget',
  'Target.detachedFromTarget',
];

/// Applies [RequestPolicy] to every request one webview makes.
///
/// WebView2 (through `webview_flutter_windows`) has no request-interception
/// API, so this speaks the engine's DevTools Protocol in-process, over the
/// plugin channel, with no network port involved: `Fetch.enable` on the page
/// itself, and auto-attach (`flatten`, wait-for-debugger) so that frames living
/// in other processes are armed before they can send anything.
///
/// One shield belongs to one webview. It must be started before that webview's
/// first navigation; [RequestFilter] does that and keeps the set of shields.
///
/// If the connection closes while the shield is started, [onLost] fires once.
/// A deliberate [stop] is never a loss.
class PageShield {
  PageShield({
    required this.transport,
    required this.policy,
    this.onBlocked,
    this.onLost,
  });

  final CdpTransport transport;
  final RequestPolicy policy;

  /// Called with the page's host for every request that was blocked.
  final void Function(String host)? onBlocked;

  /// Called once when a started shield loses its connection.
  final VoidCallback? onLost;

  static const _patterns = {
    'patterns': [
      {'urlPattern': '*', 'requestStage': 'Request'},
    ],
  };
  static const _autoAttach = {
    'autoAttach': true,
    'waitForDebuggerOnStart': true,
    'flatten': true,
  };

  /// The webview's own session (events and calls without a session id).
  static const _page = '';

  StreamSubscription<CdpEvent>? _sub;
  bool _started = false;
  bool _stopped = false;

  /// The page's main frame, to tell a frame inside the page from the page.
  String? _mainFrame;

  /// The address sub-requests of this page are judged against.
  String _pageUrl = '';

  /// Child sessions (frames in other processes) that were armed, with the
  /// session each one attached from and its target type.
  final Set<String> _armed = {};
  final Map<String, String> _parent = {};
  final Map<String, String> _type = {};

  /// True while the page is being filtered over an open connection.
  bool get connected => _started && !_stopped && transport.isOpen;

  /// Arms the page and its frames. Returns true when filtering is live; on any
  /// failure nothing is left intercepting. [url] is the page's current address
  /// if it already has one.
  Future<bool> start({String url = ''}) async {
    if (_stopped || !transport.isOpen) return false;
    if (_started) return true;
    _pageUrl = url;
    _sub = transport.events.listen(_onEvent, onDone: _onDone, onError: (Object _) {});
    try {
      final tree = await _sendQuiet('Page.getFrameTree');
      final frame = (tree['frameTree'] as Map?)?['frame'];
      final id = frame is Map ? frame['id'] : null;
      if (id is String && id.isNotEmpty) _mainFrame = id;
      await transport.send('Fetch.enable', _patterns);
      await transport.send('Target.setAutoAttach', _autoAttach);
    } catch (_) {
      await stop();
      return false;
    }
    if (_stopped) return false; // stopped, or the connection dropped, meanwhile
    _started = true;
    return true;
  }

  /// Reports the page's current address, for commits that raise no document
  /// request (back/forward from cache, same-document changes).
  void noteUrl(String url) {
    if (url.isEmpty || url.startsWith('chrome-error:')) return;
    _pageUrl = url;
  }

  /// Stops filtering and releases the interception, leaving the connection
  /// open for its owner. Safe to call twice, or after the connection is gone.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _started = false;
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
    final children = _armed.toList();
    _armed.clear();
    _parent.clear();
    _type.clear();
    if (!transport.isOpen) return;
    for (final s in children) {
      await _sendQuiet('Fetch.disable', null, s);
    }
    await _sendQuiet('Target.setAutoAttach', {
      'autoAttach': false,
      'waitForDebuggerOnStart': false,
      'flatten': true,
    });
    await _sendQuiet('Fetch.disable');
  }

  void _onDone() {
    if (_stopped) return;
    final established = _started;
    _stopped = true;
    _started = false;
    _sub = null;
    _armed.clear();
    _parent.clear();
    _type.clear();
    if (established) onLost?.call();
  }

  /// A call whose failure is not the caller's problem: answers with `{}`.
  Future<Map<String, dynamic>> _sendQuiet(
    String method, [
    Map<String, dynamic>? params,
    String session = _page,
  ]) async {
    try {
      return await transport.send(method, params, session.isEmpty ? null : session);
    } catch (_) {
      return const {};
    }
  }

  void _onEvent(CdpEvent e) {
    if (_stopped) return;
    final session = e.sessionId ?? _page;
    switch (e.method) {
      case 'Target.attachedToTarget':
        unawaited(_onAttached(e.params, session));
      case 'Target.detachedFromTarget':
        final s = e.params['sessionId'];
        if (s is String) _forget(s);
      case 'Fetch.requestPaused':
        _onPaused(session, e.params);
    }
  }

  void _forget(String session) {
    _armed.remove(session);
    _parent.remove(session);
    _type.remove(session);
  }

  Future<void> _onAttached(Map<String, dynamic> p, String parent) async {
    final session = p['sessionId'];
    final info = p['targetInfo'];
    if (session is! String || info is! Map) return;
    final type = '${info['type']}';
    final url = '${info['url'] ?? ''}';
    final waiting = p['waitingForDebugger'] == true;
    if ((type == 'page' || type == 'iframe') && !url.startsWith('devtools://')) {
      _armed.add(session);
      _parent[session] = parent;
      _type[session] = type;
      await _sendQuiet('Fetch.enable', _patterns, session);
      if (_stopped) {
        // Stopped while arming: never leave a frame intercepted with no handler.
        await _sendQuiet('Fetch.disable', null, session);
      } else {
        // Nested out-of-process frames.
        await _sendQuiet('Target.setAutoAttach', _autoAttach, session);
      }
    }
    // Never leave a target frozen, whatever its type.
    if (waiting) await _sendQuiet('Runtime.runIfWaitingForDebugger', null, session);
  }

  /// The address of the page this session belongs to: walks up from a frame's
  /// own session to the page that embeds it.
  String _topUrl(String session) {
    var s = session;
    for (var i = 0; i < 8; i++) {
      final parent = _parent[s];
      if (parent == null) break;
      s = parent;
    }
    return s == _page ? _pageUrl : '';
  }

  /// A `Document` request is a frame inside the page (not the page itself)
  /// when it comes from a frame's own session, or from a frame of the page
  /// that is not its main frame. Unknown means "the page": that keeps a
  /// navigation the user asked for from ever being blocked as a tracker.
  bool _isSubframe(String session, Object? frameId) {
    if (_parent.containsKey(session) || _type[session] == 'iframe') return true;
    final main = _mainFrame;
    if (frameId is! String || main == null) return false;
    return frameId != main;
  }

  void _onPaused(String session, Map<String, dynamic> p) {
    final requestId = p['requestId'];
    final request = p['request'];
    if (requestId is! String || request is! Map) return;
    final url = '${request['url'] ?? ''}';
    final type = '${p['resourceType'] ?? 'Other'}';
    final headers = request['headers'];
    final isDocument = type == 'Document';
    final subframe = isDocument && _isSubframe(session, p['frameId']);

    // Sub-resources and frames are judged against the top-level page, so a
    // tracker inside an ad frame is third-party to the page, not to its frame.
    var documentUrl = _topUrl(session);
    if (documentUrl.isEmpty && !isDocument && headers is Map) {
      final ref = headers['Referer'] ?? headers['referer'];
      if (ref is String && ref.isNotEmpty) documentUrl = ref;
    }
    if (isDocument && !subframe) {
      // The page itself is navigating: remember it for later sub-requests.
      _pageUrl = url;
    }

    RequestDecision d;
    try {
      d = policy.decide(url: url, documentUrl: documentUrl, resourceType: type, subframe: subframe);
    } catch (_) {
      d = const AllowRequest();
    }

    switch (d) {
      case AllowRequest():
        unawaited(_sendQuiet('Fetch.continueRequest', {'requestId': requestId}, session));
      case BlockRequest():
        onBlocked?.call(Uri.tryParse(documentUrl)?.host ?? '');
        unawaited(_sendQuiet('Fetch.failRequest', {'requestId': requestId, 'errorReason': 'BlockedByClient'}, session));
      case UpgradeRequest(:final httpsUrl):
        unawaited(_sendQuiet('Fetch.fulfillRequest', {
          'requestId': requestId,
          'responseCode': 307,
          'responseHeaders': [
            {'name': 'Location', 'value': httpsUrl},
            {'name': 'Cache-Control', 'value': 'no-store'},
          ],
        }, session));
      case WarnRequest(:final kind, :final host):
        unawaited(_sendQuiet('Fetch.fulfillRequest', {
          'requestId': requestId,
          'responseCode': 200,
          'responseHeaders': [
            {'name': 'Content-Type', 'value': 'text/html; charset=utf-8'},
            {'name': 'Cache-Control', 'value': 'no-store'},
          ],
          'body': base64Encode(utf8.encode(deceptiveSitePage(kind, host, url))),
        }, session));
    }
  }
}

/// Self-contained interstitial. No scripts, no external resources.
String deceptiveSitePage(String kind, String host, String url) {
  String esc(String s) => const HtmlEscape().convert(s);
  return '<!doctype html><meta charset="utf-8"><title>Deceptive site blocked</title>'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{font:16px system-ui,sans-serif;background:#1b1115;color:#f4e9ea;'
      'display:grid;place-items:center;min-height:100vh;margin:0}main{max-width:560px;padding:32px}'
      'h1{color:#ff8a80;font-size:26px}code{background:#00000055;padding:2px 6px;border-radius:4px}</style>'
      '<main><h1>Deceptive site blocked</h1>'
      '<p><code>${esc(host)}</code> is on a list of sites that distribute malware or run scams. '
      'Cinder stopped the page from loading to protect you.</p>'
      '<p>Close this tab, or go back to where you came from.</p>'
      '<p style="font-size:13px;opacity:.7">Source: abuse.ch URLhaus host list. '
      'You can turn this protection off for a site from the lock icon in the address bar.</p></main>';
}
