import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// "Clear browsing data" (Ctrl+Shift+Delete): what can be cleared, for how far
/// back, and the work itself.
///
/// Honest limits, shown in the dialog too:
///  * the time range applies to **history**; the engine clears **cookies** and
///    the **cache** completely (it has no "last hour" call);
///  * one site's local storage, caches and cookies are cleared from that site's
///    lock-icon panel (`SiteData`), not here.

enum ClearRange { lastHour, lastDay, lastWeek, allTime }

extension ClearRangeInfo on ClearRange {
  String get label => switch (this) {
        ClearRange.lastHour => 'Last hour',
        ClearRange.lastDay => 'Last 24 hours',
        ClearRange.lastWeek => 'Last 7 days',
        ClearRange.allTime => 'All time',
      };

  /// Everything at or after this moment is cleared; null means everything.
  DateTime? cutoff(DateTime now) => switch (this) {
        ClearRange.lastHour => now.subtract(const Duration(hours: 1)),
        ClearRange.lastDay => now.subtract(const Duration(hours: 24)),
        ClearRange.lastWeek => now.subtract(const Duration(days: 7)),
        ClearRange.allTime => null,
      };
}

class BrowsingDataSelection {
  const BrowsingDataSelection({
    this.history = true,
    this.cookies = false,
    this.cache = false,
  });

  final bool history;
  final bool cookies;
  final bool cache;

  bool get isEmpty => !history && !cookies && !cache;

  BrowsingDataSelection copyWith({bool? history, bool? cookies, bool? cache}) =>
      BrowsingDataSelection(
        history: history ?? this.history,
        cookies: cookies ?? this.cookies,
        cache: cache ?? this.cache,
      );
}

/// What happened, per part. A part that was not asked for is null.
class BrowsingDataResult {
  const BrowsingDataResult({this.historyRemoved, this.cookies, this.cache});

  /// How many history and search records were removed (null: not asked for,
  /// -1: it failed).
  final int? historyRemoved;
  final bool? cookies;
  final bool? cache;

  bool get ok => historyRemoved != -1 && cookies != false && cache != false;

  /// One sentence for the confirmation message.
  String summary() {
    if (!ok) {
      final failed = [
        if (historyRemoved == -1) 'history',
        if (cookies == false) 'cookies',
        if (cache == false) 'cached files',
      ];
      return 'Could not clear ${failed.join(', ')}.';
    }
    final done = [
      if (historyRemoved != null) 'history',
      if (cookies == true) 'cookies',
      if (cache == true) 'cached files',
    ];
    return done.isEmpty ? 'Nothing selected.' : 'Cleared ${done.join(', ')}.';
  }
}

class BrowsingData {
  const BrowsingData._();

  /// Clears cookies and/or the HTTP cache of the whole engine profile through
  /// [transport]. Each part is independent: one failing does not skip the other.
  static Future<({bool? cookies, bool? cache})> clearEngine({
    required CdpTransport transport,
    required bool cookies,
    required bool cache,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    Future<bool> call(String method) async {
      if (!transport.isOpen) return false;
      try {
        await transport.send(method, const {}).timeout(timeout);
        return true;
      } catch (_) {
        return false;
      }
    }

    final c = cookies ? await call('Network.clearBrowserCookies') : null;
    final k = cache ? await call('Network.clearBrowserCache') : null;
    return (cookies: c, cache: k);
  }

  /// Runs the whole request. [clearHistory] gets the cutoff (null = all) and
  /// returns how many records it removed; [engine] returns an open connection
  /// to the browser engine, or null when there is none.
  static Future<BrowsingDataResult> run({
    required BrowsingDataSelection selection,
    required ClearRange range,
    required DateTime now,
    required Future<int> Function(DateTime? since) clearHistory,
    required Future<CdpTransport?> Function() engine,
  }) async {
    int? removed;
    if (selection.history) {
      try {
        removed = await clearHistory(range.cutoff(now));
      } catch (_) {
        removed = -1;
      }
    }
    bool? cookies;
    bool? cache;
    if (selection.cookies || selection.cache) {
      CdpTransport? t;
      try {
        t = await engine();
      } catch (_) {}
      if (t == null) {
        cookies = selection.cookies ? false : null;
        cache = selection.cache ? false : null;
      } else {
        final r = await clearEngine(
          transport: t,
          cookies: selection.cookies,
          cache: selection.cache,
        );
        cookies = r.cookies;
        cache = r.cache;
      }
    }
    return BrowsingDataResult(historyRemoved: removed, cookies: cookies, cache: cache);
  }
}
