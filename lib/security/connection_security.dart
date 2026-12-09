import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dart:typed_data';

/// What the engine says about the connection of the page in a tab, and how the
/// lock icon and site panel turn that into words.
///
/// The source is the DevTools Protocol's `Security.visibleSecurityStateChanged`
/// event, read over the tab's in-process connection (see `TabSecurity`). The
/// engine is the one that validates certificates and blocks mixed content;
/// Cinder only reports what it is told, and says so plainly when it is told
/// nothing. Everything in the payload comes from the network (certificate
/// names, for instance), so it is bounded and cleaned before anyone shows it.

/// The one event this feature subscribes to. Kept next to the parser so the
/// tab's transport and the native allow-list name exactly what is parsed here.
const List<String> kSecurityEvents = ['Security.visibleSecurityStateChanged'];

/// The engine's own verdict, as named by the protocol.
enum SecurityLevel { secure, neutral, insecure, insecureBroken, info, unknown }

const int _maxText = 256;
const int _maxIssues = 32;
const int _maxChain = 8;
const int _maxDerBytes = 64 * 1024;

/// A string from the network, made safe to put on screen: no control or
/// direction-changing characters (a certificate name must not be able to
/// reorder the text around it), and a length cap.
String cleanForDisplay(Object? raw, {int max = _maxText}) {
  if (raw is! String) return '';
  final out = StringBuffer();
  var count = 0;
  for (final r in raw.runes) {
    final control = r < 0x20 || (r >= 0x7f && r < 0xa0);
    final bidi =
        (r >= 0x202a && r <= 0x202e) ||
        (r >= 0x2066 && r <= 0x2069) ||
        r == 0x200e ||
        r == 0x200f ||
        r == 0x061c;
    final zeroWidth = r == 0x200b || r == 0x200c || r == 0x200d || r == 0x2060 || r == 0xfeff;
    if (control || bidi || zeroWidth) continue;
    out.writeCharCode(r);
    if (++count >= max) break;
  }
  return out.toString().trim();
}

DateTime? _seconds(Object? v) {
  if (v is! num || !v.isFinite) return null;
  // Years 1970 to 9999 only; anything else is a corrupt value.
  if (v < 0 || v > 253402300799) return null;
  return DateTime.fromMillisecondsSinceEpoch((v * 1000).round(), isUtc: true);
}

/// The TLS connection and server certificate, as the engine reports them.
class CertificateSecurityState {
  const CertificateSecurityState({
    this.protocol = '',
    this.keyExchange = '',
    this.keyExchangeGroup = '',
    this.cipher = '',
    this.mac = '',
    this.subjectName = '',
    this.issuer = '',
    this.validFrom,
    this.validTo,
    this.networkError = '',
    this.weakSignature = false,
    this.sha1Signature = false,
    this.obsoleteProtocol = false,
    this.obsoleteKeyExchange = false,
    this.obsoleteCipher = false,
    this.obsoleteSignature = false,
    this.chain = const [],
  });

  /// "TLS 1.3" and the like.
  final String protocol;
  final String keyExchange;

  /// The key-exchange group the engine negotiated ("X25519", or a hybrid such
  /// as "X25519MLKEM768"). Shown as reported; Cinder claims nothing about it.
  final String keyExchangeGroup;
  final String cipher;
  final String mac;

  /// The certificate's common name and its issuer's, as the engine reports them.
  final String subjectName;
  final String issuer;
  final DateTime? validFrom;
  final DateTime? validTo;

  /// The engine's certificate error ("net::ERR_CERT_DATE_INVALID"), or empty.
  final String networkError;
  final bool weakSignature;
  final bool sha1Signature;
  final bool obsoleteProtocol;
  final bool obsoleteKeyExchange;
  final bool obsoleteCipher;
  final bool obsoleteSignature;

  /// The server's certificate chain, leaf first, as DER.
  final List<Uint8List> chain;

  bool get hasCertificateError => networkError.isNotEmpty;

  bool get hasObsoleteCrypto =>
      obsoleteProtocol || obsoleteKeyExchange || obsoleteCipher || obsoleteSignature;

  bool get hasWeakCertificate => weakSignature || sha1Signature;
}

/// The engine's report for the page that is showing.
class VisibleSecurityState {
  const VisibleSecurityState({required this.level, this.certificate, this.issues = const []});

  final SecurityLevel level;
  final CertificateSecurityState? certificate;

  /// The engine's issue ids ("displayed-mixed-content", "cert-error", ...).
  final List<String> issues;
}

SecurityLevel _level(Object? v) => switch (v) {
  'secure' => SecurityLevel.secure,
  'neutral' => SecurityLevel.neutral,
  'insecure' => SecurityLevel.insecure,
  'insecure-broken' => SecurityLevel.insecureBroken,
  'info' => SecurityLevel.info,
  _ => SecurityLevel.unknown,
};

bool _flag(Object? v) => v == true;

/// Parses the params of `Security.visibleSecurityStateChanged`. Returns null for
/// anything that is not the expected shape; never throws.
VisibleSecurityState? parseVisibleSecurityState(Object? params) {
  try {
    if (params is! Map) return null;
    final v = params['visibleSecurityState'];
    if (v is! Map) return null;
    final issues = <String>[];
    final rawIssues = v['securityStateIssueIds'];
    if (rawIssues is List) {
      for (final i in rawIssues) {
        final s = cleanForDisplay(i, max: 64);
        if (s.isNotEmpty && issues.length < _maxIssues) issues.add(s);
      }
    }
    CertificateSecurityState? cert;
    final c = v['certificateSecurityState'];
    if (c is Map) {
      final chain = <Uint8List>[];
      final rawChain = c['certificate'];
      if (rawChain is List) {
        for (final entry in rawChain) {
          if (chain.length >= _maxChain) break;
          if (entry is! String || entry.length > _maxDerBytes * 2) continue;
          try {
            final der = base64.decode(entry);
            if (der.isNotEmpty && der.length <= _maxDerBytes) chain.add(der);
          } catch (_) {
            // A malformed entry is skipped, not trusted.
          }
        }
      }
      cert = CertificateSecurityState(
        protocol: cleanForDisplay(c['protocol'], max: 32),
        keyExchange: cleanForDisplay(c['keyExchange'], max: 64),
        keyExchangeGroup: cleanForDisplay(c['keyExchangeGroup'], max: 64),
        cipher: cleanForDisplay(c['cipher'], max: 64),
        mac: cleanForDisplay(c['mac'], max: 64),
        subjectName: cleanForDisplay(c['subjectName']),
        issuer: cleanForDisplay(c['issuer']),
        validFrom: _seconds(c['validFrom']),
        validTo: _seconds(c['validTo']),
        networkError: cleanForDisplay(c['certificateNetworkError'], max: 64),
        weakSignature: _flag(c['certificateHasWeakSignature']),
        sha1Signature: _flag(c['certificateHasSha1Signature']),
        obsoleteProtocol: _flag(c['obsoleteSslProtocol']),
        obsoleteKeyExchange: _flag(c['obsoleteSslKeyExchange']),
        obsoleteCipher: _flag(c['obsoleteSslCipher']),
        obsoleteSignature: _flag(c['obsoleteSslSignature']),
        chain: chain,
      );
    }
    return VisibleSecurityState(level: _level(v['securityState']), certificate: cert, issues: issues);
  } catch (_) {
    return null;
  }
}

/// How sure the lock icon can be, and what it says.
enum ConnectionKind {
  /// https, and the engine reports a valid, modern, fully secure connection.
  secure,

  /// https, but the engine reports mixed content, obsolete crypto or a weak
  /// certificate.
  notFullySecure,

  /// https, but the engine reports a certificate error.
  certificateError,

  /// A plain http page.
  insecureHttp,

  /// https, still loading, no report yet.
  checking,

  /// https, finished loading, and the engine never reported. Cinder does not
  /// claim a secure connection it could not confirm.
  unverified,

  /// A Cinder page, a file, an extension page and the like.
  internal,

  /// No page.
  none,
}

class ConnectionView {
  const ConnectionView({
    required this.kind,
    required this.label,
    required this.summary,
    this.reasons = const [],
  });

  final ConnectionKind kind;

  /// Short: "Connection secure".
  final String label;

  /// One or two sentences for the panel's detail line.
  final String summary;

  /// Specific problems, each one sentence.
  final List<String> reasons;

  bool get isWarning =>
      kind == ConnectionKind.notFullySecure ||
      kind == ConnectionKind.certificateError ||
      kind == ConnectionKind.insecureHttp;
}

/// What a certificate error code means, in plain words. Unknown codes still
/// show the (cleaned) code, so nothing is hidden.
String certificateErrorText(String networkError) {
  final code = networkError.replaceFirst('net::', '');
  return switch (code) {
    'ERR_CERT_AUTHORITY_INVALID' => 'The certificate was not issued by an authority this PC trusts.',
    'ERR_CERT_DATE_INVALID' => 'The certificate has expired or is not valid yet.',
    'ERR_CERT_COMMON_NAME_INVALID' => 'The certificate is for a different site name.',
    'ERR_CERT_REVOKED' => 'The certificate has been revoked by its issuer.',
    'ERR_CERT_WEAK_SIGNATURE_ALGORITHM' => 'The certificate is signed with a weak algorithm.',
    'ERR_CERT_WEAK_KEY' => 'The certificate uses a weak key.',
    'ERR_CERT_CONTAINS_ERRORS' => 'The certificate is malformed.',
    'ERR_CERT_NAME_CONSTRAINT_VIOLATION' => 'The certificate breaks its issuer’s naming rules.',
    'ERR_CERT_VALIDITY_TOO_LONG' => 'The certificate is valid for longer than browsers allow.',
    'ERR_CERT_SYMANTEC_LEGACY' => 'The certificate comes from a distrusted authority.',
    'ERR_CERTIFICATE_TRANSPARENCY_REQUIRED' =>
      'The certificate is missing the public-log proof browsers require.',
    _ => 'The browser engine rejected this site’s certificate ($code).',
  };
}

/// Plain words for the engine's issue ids. Unknown ids are left out rather than
/// shown raw.
List<String> _issueReasons(List<String> issues) {
  final out = <String>[];
  void add(String s) {
    if (!out.contains(s)) out.add(s);
  }

  for (final id in issues) {
    if (id.contains('mixed-form')) {
      add('A form on this page would be sent without encryption.');
    } else if (id.contains('mixed-content')) {
      add(
        'Parts of this page were loaded without encryption, so someone on the network '
        'could read or change them.',
      );
    } else if (id.contains('cert-error')) {
      add('Content on this page was loaded despite a certificate error.');
    } else if (id == 'connection-not-fully-secure') {
      add('The connection uses settings the engine no longer considers secure.');
    } else if (id.contains('insecure-input')) {
      add('You entered information on a page that is not fully secure.');
    }
  }
  return out;
}

String _hostOf(String url) => Uri.tryParse(url)?.host ?? '';

/// This machine itself: nothing travels over a network, so plain http there is
/// not a security problem (developers run sites this way).
bool _isLoopbackHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.localhost')) return true;
  return InternetAddress.tryParse(h)?.isLoopback ?? false;
}

/// The short word shown next to the lock for a weak connection, like the
/// "Not secure" label other browsers put in the address bar. Null when there is
/// nothing to warn about (a secure page, a Cinder page, a page on this machine).
///
/// Plain http on a LAN address still gets the label: others on that network
/// can read it.
String? connectionBadgeText(ConnectionView view, String url) {
  switch (view.kind) {
    case ConnectionKind.insecureHttp:
      return _isLoopbackHost(_hostOf(url)) ? null : 'Not secure';
    case ConnectionKind.certificateError:
      return 'Not secure';
    case ConnectionKind.notFullySecure:
      return 'Not fully secure';
    case ConnectionKind.secure:
    case ConnectionKind.checking:
    case ConnectionKind.unverified:
    case ConnectionKind.internal:
    case ConnectionKind.none:
      return null;
  }
}

/// Decides what the lock icon and the panel say.
///
/// [state] must be the engine's report for the page that is showing ([url]);
/// pass null when there is none yet (or it belongs to a previous page).
/// [loading] only matters when there is no report: a page that is still
/// loading is "being checked", one that finished is "not confirmed".
ConnectionView connectionView({
  required String url,
  required VisibleSecurityState? state,
  required bool loading,
}) {
  if (url.isEmpty) {
    return const ConnectionView(kind: ConnectionKind.none, label: '', summary: '');
  }
  final scheme = Uri.tryParse(url)?.scheme.toLowerCase();
  if (scheme == 'http') {
    return const ConnectionView(
      kind: ConnectionKind.insecureHttp,
      label: 'Connection not secure',
      summary:
          'This page was loaded over HTTP, so others on your network could read or change it. '
          'Don’t enter passwords or payment details here.',
    );
  }
  if (scheme != 'https') {
    return const ConnectionView(
      kind: ConnectionKind.internal,
      label: 'Cinder page',
      summary: 'Connection security details are unavailable for this address.',
    );
  }

  if (state == null) {
    if (loading) {
      return const ConnectionView(
        kind: ConnectionKind.checking,
        label: 'Checking connection…',
        summary: 'Waiting for the browser engine to report this site’s certificate.',
      );
    }
    return const ConnectionView(
      kind: ConnectionKind.unverified,
      label: 'Connection not confirmed',
      summary:
          'This page was loaded over HTTPS, but the browser engine did not report its '
          'certificate to Cinder, so Cinder cannot confirm the connection is secure.',
    );
  }

  final cert = state.certificate;
  final reasons = <String>[];
  if (cert != null && cert.hasCertificateError) {
    reasons.add(certificateErrorText(cert.networkError));
  }
  reasons.addAll(_issueReasons(state.issues));
  if (cert != null) {
    if (cert.obsoleteProtocol) reasons.add('The connection uses an outdated version of TLS.');
    if (cert.obsoleteKeyExchange) reasons.add('The connection uses an outdated key exchange.');
    if (cert.obsoleteCipher) reasons.add('The connection uses an outdated cipher.');
    if (cert.obsoleteSignature || cert.weakSignature || cert.sha1Signature) {
      reasons.add('The certificate is signed with a weak algorithm.');
    }
  }

  final broken =
      (cert?.hasCertificateError ?? false) ||
      state.level == SecurityLevel.insecureBroken ||
      state.level == SecurityLevel.insecure;
  if (broken) {
    return ConnectionView(
      kind: ConnectionKind.certificateError,
      label: 'Connection not secure',
      summary: 'The browser engine does not trust this connection. Don’t enter anything private here.',
      reasons: reasons,
    );
  }
  if (state.level == SecurityLevel.secure && reasons.isEmpty) {
    final host = _hostOf(url);
    return ConnectionView(
      kind: ConnectionKind.secure,
      label: 'Connection secure',
      summary:
          'What you send to ${host.isEmpty ? 'this site' : host} and receive from it is encrypted '
          'on the way, and the browser engine accepted its certificate.',
    );
  }
  // Neutral or unknown over https, or secure with caveats.
  if (reasons.isEmpty) {
    reasons.add('The browser engine did not rate this connection as fully secure.');
  }
  return ConnectionView(
    kind: ConnectionKind.notFullySecure,
    label: 'Connection not fully secure',
    summary: 'This page is encrypted, but something about the connection is weaker than it should be.',
    reasons: reasons,
  );
}
