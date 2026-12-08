import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/security/connection_security.dart';

/// Keeps the engine's connection-security report for one tab.
///
/// It listens on the tab's in-process DevTools connection for
/// `Security.visibleSecurityStateChanged` and turns `Security.enable` on, which
/// makes the engine send the current state straight away. The report is about
/// "the page that is showing", and the event carries no address, so the tracker
/// ties it to the page's origin: when the tab moves to another origin the old
/// report is dropped at once (never shown against the new page) and the
/// engine is asked again with disable then enable (measured against Chromium:
/// that re-sends the current state; a second enable alone does not).
///
/// If the connection never delivers anything, [state] stays null and the
/// address bar and panel say the connection could not be confirmed. Nothing
/// here ever reports a connection as secure on its own.
class TabSecurity extends ChangeNotifier {
  CdpTransport? _transport;
  StreamSubscription<CdpEvent>? _sub;
  VisibleSecurityState? _state;

  /// The origin of the page the tab is on, and the one [_state] was received for.
  String _origin = '';
  String _stateOrigin = '';
  Future<void>? _resync;
  bool _disposed = false;

  /// The engine's report for the page that is showing, or null if there is none
  /// (yet, or at all).
  VisibleSecurityState? get state => _state;

  bool get isAttached => _transport != null;

  /// Starts listening on [transport] and asks for the current state. Replaces an
  /// earlier attachment. Never throws; a failure just leaves [state] null.
  Future<void> attach(CdpTransport transport) async {
    _detachQuietly();
    _transport = transport;
    _sub = transport.events.listen(_onEvent, onDone: () => _onClosed(transport), onError: (Object _) {});
    try {
      await transport.send('Security.enable');
    } catch (_) {
      // The engine did not take it; the panel will say the state is unconfirmed.
    }
  }

  /// The tab's webview went away (sleep, close): forget everything about it.
  void detach() {
    _detachQuietly();
    if (_state != null) {
      _state = null;
      _notify();
    }
  }

  void _detachQuietly() {
    unawaited(_sub?.cancel());
    _sub = null;
    _transport = null;
    _resync = null;
  }

  void _onClosed(CdpTransport transport) {
    if (!identical(transport, _transport)) return;
    detach();
  }

  void _onEvent(CdpEvent e) {
    // Only the page's own session: frames and workers have their own states.
    if (e.sessionId != null || !kSecurityEvents.contains(e.method)) return;
    final s = parseVisibleSecurityState(e.params);
    if (s == null) return;
    _state = s;
    _stateOrigin = _origin;
    _notify();
  }

  /// The tab's address changed to [url].
  void pageUrlChanged(String url) {
    final o = originOf(url);
    if (o == _origin) return;
    _origin = o;
    if (_state != null && _stateOrigin != o) {
      _state = null;
      _notify();
      unawaited(resync());
    }
  }

  /// Asks the engine for the current state again. Calls made while one is
  /// running share it.
  Future<void> resync() {
    final t = _transport;
    if (t == null || !t.isOpen) return Future.value();
    return _resync ??= () async {
      try {
        await t.send('Security.disable');
        await t.send('Security.enable');
      } catch (_) {
        // Stays unconfirmed.
      } finally {
        _resync = null;
      }
    }();
  }

  /// A page finished loading with no report: ask once more.
  void pageFinishedLoading() {
    if (_state == null) unawaited(resync());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _detachQuietly();
    super.dispose();
  }

  /// "https://host:port" of [url], or empty for an address with no host.
  static String originOf(String url) {
    final u = Uri.tryParse(url);
    if (u == null || u.host.isEmpty) return '';
    return '${u.scheme.toLowerCase()}://${u.host.toLowerCase()}:${u.hasPort ? u.port : ''}';
  }
}
