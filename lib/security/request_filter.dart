import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/security/page_shield.dart';
import 'package:saboor_browser/security/request_policy.dart';

/// Applies [RequestPolicy] to every request the browser makes, by keeping one
/// [PageShield] per webview.
///
/// Each webview is filtered over its own in-process DevTools connection (see
/// [PageShield]); nothing listens on a network port. A webview must be
/// attached before its first navigation, or its first requests go unfiltered:
/// the owner attaches right after the webview is created and only then lets it
/// navigate.
///
/// A webview whose connection drops is reported through [onLost] and forgotten
/// ([isLive] turns false); the owner re-attaches it and must not show
/// "protected" meanwhile.
class RequestFilter {
  RequestFilter({required this.policy, this.onLost});

  final RequestPolicy policy;

  /// Called once with the key of a webview whose live shield lost its
  /// connection (never for [detach] or [dispose]).
  final void Function(Object key)? onLost;

  final Map<Object, PageShield> _shields = {};
  bool _disposed = false;

  /// Blocked sub-resource counts per page host (shown in the site panel),
  /// across all webviews.
  final Map<String, int> blockedByHost = {};
  final ValueNotifier<int> blockedTotal = ValueNotifier<int>(0);

  /// True while the webview behind [key] is being filtered.
  bool isLive(Object key) => _shields[key]?.connected ?? false;

  /// Starts filtering the webview behind [key] over [transport] (which must
  /// have subscribed to [kShieldEvents]). Replaces an earlier shield for the
  /// same key. [url] is the webview's current address, if it has one. Returns
  /// true when filtering is live.
  Future<bool> attach(Object key, CdpTransport transport, {String url = ''}) async {
    if (_disposed) return false;
    await detach(key);
    if (_disposed) return false;
    late final PageShield shield;
    shield = PageShield(
      transport: transport,
      policy: policy,
      onBlocked: _count,
      onLost: () => _lost(key, shield),
    );
    _shields[key] = shield;
    final ok = await shield.start(url: url);
    if (!identical(_shields[key], shield)) {
      // Detached, replaced or disposed while starting.
      await shield.stop();
      return false;
    }
    if (!ok) {
      _shields.remove(key);
      return false;
    }
    return true;
  }

  /// Stops filtering the webview behind [key] and releases its interception.
  /// Its connection stays open for its owner. Harmless if it is not attached.
  Future<void> detach(Object key) async {
    final shield = _shields.remove(key);
    await shield?.stop();
  }

  /// Passes the webview's current address on to its shield.
  void pageUrlChanged(Object key, String url) => _shields[key]?.noteUrl(url);

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final all = _shields.values.toList();
    _shields.clear();
    await Future.wait([for (final s in all) s.stop()]);
    blockedTotal.dispose();
  }

  void _count(String host) {
    blockedByHost[host] = (blockedByHost[host] ?? 0) + 1;
    if (!_disposed) blockedTotal.value++;
  }

  void _lost(Object key, PageShield shield) {
    if (_disposed || !identical(_shields[key], shield)) return;
    _shields.remove(key);
    onLost?.call(key);
  }

  /// Self-contained interstitial. No scripts, no external resources.
  static String warningPage(String kind, String host, String url) => deceptiveSitePage(kind, host, url);
}
