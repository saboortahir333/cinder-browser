import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/security/connection_security.dart' show cleanForDisplay;
import 'package:saboor_browser/security/site_data.dart' show SiteData;

/// What the site panel shows about a site's cookies: how many, and which.
///
/// Read-only and memory-only. The list is fetched from the engine when the panel
/// opens and dropped when it closes: nothing here is written to disk, to
/// preferences or to the cloud, and a cookie's *value* is never read at all (a
/// value can be a session token). Only the descriptive fields are kept.
///
/// "Cookies in use" means the cookies the engine would send to this page's own
/// address. Third-party cookies set by embedded content are not counted.
class CookieInfo {
  const CookieInfo({
    required this.name,
    required this.domain,
    required this.path,
    required this.secure,
    required this.httpOnly,
    required this.session,
    this.expires,
    this.sameSite = '',
  });

  final String name;
  final String domain;
  final String path;
  final bool secure;
  final bool httpOnly;

  /// Gone when the browser closes.
  final bool session;

  /// When a persistent cookie expires, if known.
  final DateTime? expires;
  final String sameSite;
}

class CookieSummary {
  const CookieSummary({required this.cookies, required this.total});

  /// Up to [maxListed] cookies, sorted by domain then name.
  final List<CookieInfo> cookies;

  /// How many the engine reported (may exceed [cookies]).
  final int total;

  static const int maxListed = 200;

  bool get truncated => total > cookies.length;
  int get sessionCount => cookies.where((c) => c.session).length;

  /// Distinct domains the cookies belong to (listed ones).
  int get domainCount => {for (final c in cookies) c.domain}.length;
}

DateTime? _expiry(Object? v) {
  if (v is! num || !v.isFinite || v <= 0 || v > 253402300799) return null;
  return DateTime.fromMillisecondsSinceEpoch((v * 1000).round(), isUtc: true);
}

/// Reads the descriptive fields of the cookies in a `Network.getCookies` reply.
/// Anything malformed is skipped; never throws. The `value` field is not read.
CookieSummary parseCookieSummary(Object? reply) {
  final out = <CookieInfo>[];
  var total = 0;
  try {
    final list = reply is Map ? reply['cookies'] : null;
    if (list is List) {
      for (final c in list) {
        if (c is! Map) continue;
        final name = cleanForDisplay(c['name'], max: 128);
        final domain = cleanForDisplay(c['domain'], max: 255);
        if (name.isEmpty && domain.isEmpty) continue;
        total++;
        if (out.length >= CookieSummary.maxListed) continue;
        final expires = c['expires'];
        out.add(
          CookieInfo(
            name: name,
            domain: domain,
            path: cleanForDisplay(c['path'], max: 128),
            secure: c['secure'] == true,
            httpOnly: c['httpOnly'] == true,
            // The engine marks session cookies with session:true and expires:-1.
            session: c['session'] == true || (expires is num && expires <= 0),
            expires: _expiry(expires),
            sameSite: cleanForDisplay(c['sameSite'], max: 16),
          ),
        );
      }
    }
  } catch (_) {
    // Whatever was read before the problem is what we show.
  }
  out.sort((a, b) {
    final d = a.domain.compareTo(b.domain);
    return d != 0 ? d : a.name.compareTo(b.name);
  });
  return CookieSummary(cookies: out, total: total);
}

/// The cookies the engine would send to [url]'s origin, through [transport] (the
/// tab's own in-process connection). Null when [url] is not an http(s) page, the
/// connection is closed, or the engine does not answer in time.
Future<CookieSummary?> readCookieSummary({
  required CdpTransport transport,
  required String url,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final origin = SiteData.normalizeOrigin(url);
  if (origin == null || !transport.isOpen) return null;
  try {
    final reply = await transport
        .send('Network.getCookies', {
          'urls': [origin],
        })
        .timeout(timeout);
    return parseCookieSummary(reply);
  } catch (_) {
    return null;
  }
}
