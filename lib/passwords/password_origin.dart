import 'package:saboor_browser/browser/url_policy.dart';

/// Which saved logins may be offered on which page.
///
/// A saved login belongs to an *origin* (`scheme://host[:port]`). Matching is
/// deliberately strict, because filling a password into the wrong site is the
/// one mistake a password manager must never make:
///
///  * scheme, host and port must all match (default ports are ignored);
///  * a login saved on `https://` is never offered on plain `http://` (that
///    would hand a secret to anyone on the network); the reverse is allowed,
///    because an `http://` login moving to `https://` is an upgrade;
///  * `www.example.com` and `example.com` are treated as the same site, the
///    one equivalence nearly every site relies on;
///  * subdomains are NOT merged (`accounts.example.com` is a different site
///    from `example.com`): without a complete public-suffix list that rule
///    would also merge `a.github.io` with `b.github.io`;
///  * only http(s) pages can ever receive or provide a login.
class PasswordOrigin {
  PasswordOrigin._();

  static const int maxLength = 2048;

  /// The normalised origin of [url], or `null` when [url] is not an ordinary
  /// web address (about:, file:, data:, extension pages, the browser's own
  /// `.cinder.local` pages, user-info tricks, ...).
  static String? of(String url) {
    if (url.isEmpty || url.length > 8192) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    var host = uri.host.toLowerCase();
    // Dart percent-encodes non-ASCII hosts; the browser reports them as
    // punycode, so both spellings must end up as the same ASCII host.
    if (host.contains('%')) {
      try {
        host = Uri.decodeComponent(host);
      } catch (_) {
        return null;
      }
    }
    host = UrlPolicy.displayHost(host);
    if (host.isEmpty || host.length > 253) return null;
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    if (host.isEmpty) return null;
    if (host == 'cinder.local' || host.endsWith('.cinder.local')) return null;
    // Control characters or whitespace never belong in a host.
    if (RegExp(r'[\s\u0000-\u001f]').hasMatch(host)) return null;
    final defaultPort = scheme == 'https' ? 443 : 80;
    final port = uri.hasPort && uri.port != defaultPort ? ':${uri.port}' : '';
    return '$scheme://$host$port';
  }

  /// Normalises something a person typed or an import file contained into an
  /// origin: adds `https://` to a bare host and drops any path or query.
  static String? fromLoose(String text) {
    var t = text.trim();
    if (t.isEmpty || t.length > 8192) return null;
    if (!t.contains('://')) {
      // "example.com/login" -> https://example.com/login. A leading scheme-like
      // token such as "android" or "javascript:" must not slip through.
      if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:(?!\d+(/|$))').hasMatch(t)) {
        return null;
      }
      t = 'https://$t';
    }
    return of(t);
  }

  /// The host part of an origin (without scheme and port).
  static String hostOf(String origin) {
    final uri = Uri.tryParse(origin);
    return uri?.host ?? '';
  }

  /// A short label for a list: the host, without a leading `www.`.
  static String label(String origin) {
    final host = hostOf(origin);
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// Whether a login saved for [saved] may be offered on a page at [page].
  /// Both arguments must already be normalised by [of].
  static bool matches(String saved, String page) {
    final a = _Parts.parse(saved);
    final b = _Parts.parse(page);
    if (a == null || b == null) return false;
    if (a.host != b.host) return false;
    if (a.port != b.port) return false;
    if (a.scheme == b.scheme) return true;
    // http -> https is an upgrade; https -> http would be a downgrade.
    return a.scheme == 'http' && b.scheme == 'https';
  }

  /// Whether two saved origins are the same site for de-duplication.
  static bool sameSite(String a, String b) {
    final pa = _Parts.parse(a);
    final pb = _Parts.parse(b);
    if (pa == null || pb == null) return false;
    return pa.host == pb.host && pa.port == pb.port && pa.scheme == pb.scheme;
  }
}

class _Parts {
  _Parts(this.scheme, this.host, this.port);

  final String scheme;

  /// Host with a leading `www.` removed.
  final String host;

  /// `null` for the scheme's default port, so `http://x` (80) and
  /// `https://x` (443) compare as the same port when upgrading.
  final int? port;

  static _Parts? parse(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null) return null;
    final scheme = uri.scheme;
    if (scheme != 'http' && scheme != 'https') return null;
    var host = uri.host;
    if (host.isEmpty) return null;
    if (host.startsWith('www.') && host.length > 4) host = host.substring(4);
    final defaultPort = scheme == 'https' ? 443 : 80;
    final port = uri.hasPort && uri.port != defaultPort ? uri.port : null;
    return _Parts(scheme, host, port);
  }
}
