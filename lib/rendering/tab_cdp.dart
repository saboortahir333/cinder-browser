import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// One tab's in-process DevTools connection, attached on first use.
///
/// A tab only needs it for the occasional diagnostic or site-data call, so it
/// is not opened until something asks. The connection is reused while it is
/// open, shared between callers that ask at the same time, and dropped with
/// [release] when the tab's webview goes away (sleep or close). If that
/// happens while an attach is still in flight, the late connection is closed
/// and the caller gets null rather than a connection to a dead webview.
class TabCdp {
  TabCdp(this._attach);

  final Future<CdpTransport> Function() _attach;

  CdpTransport? _live;
  Future<CdpTransport?>? _pending;

  /// Bumped by [release]; an attach that started under an older value is stale.
  int _generation = 0;

  /// The open connection, attaching one if needed. Null if it cannot attach
  /// (the webview is not ready, or went away meanwhile).
  Future<CdpTransport?> acquire() {
    final live = _live;
    if (live != null && live.isOpen) return Future.value(live);
    return _pending ??= _open();
  }

  Future<CdpTransport?> _open() async {
    final generation = _generation;
    CdpTransport? transport;
    try {
      transport = await _attach();
    } catch (_) {
      transport = null;
    }
    if (generation != _generation) {
      // Released while attaching; release() already cleared the bookkeeping.
      await transport?.close();
      return null;
    }
    _pending = null;
    _live = transport;
    return transport;
  }

  /// Closes the connection and forgets it. The next [acquire] attaches afresh.
  Future<void> release() async {
    _generation++;
    _pending = null;
    final live = _live;
    _live = null;
    await live?.close();
  }
}
