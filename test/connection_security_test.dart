import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/connection_security.dart';

/// The shapes below were captured from real headless Chrome (the engine family
/// WebView2 is built on) with `Security.enable`.
Map<String, dynamic> _http() => {
  'visibleSecurityState': {
    'securityState': 'neutral',
    'securityStateIssueIds': ['scheme-is-not-cryptographic'],
  },
};

Map<String, dynamic> _certError() => {
  'visibleSecurityState': {
    'securityState': 'insecure-broken',
    'certificateSecurityState': {
      'protocol': 'TLS 1.3',
      'keyExchange': '',
      'keyExchangeGroup': 'X25519',
      'cipher': 'CHACHA20_POLY1305',
      'certificate': [base64.encode([0x30, 0x03, 0x02, 0x01, 0x01])],
      'subjectName': 'localhost',
      'issuer': 'localhost',
      'validFrom': 1796708044,
      'validTo': 1799300044,
      'certificateNetworkError': 'net::ERR_CERT_AUTHORITY_INVALID',
      'certificateHasWeakSignature': false,
      'certificateHasSha1Signature': false,
      'modernSSL': true,
      'obsoleteSslProtocol': false,
      'obsoleteSslKeyExchange': false,
      'obsoleteSslCipher': false,
      'obsoleteSslSignature': false,
    },
    'securityStateIssueIds': ['ran-content-with-cert-error'],
  },
};

Map<String, dynamic> _secure({List<String> issues = const [], Map<String, dynamic> extra = const {}}) => {
  'visibleSecurityState': {
    'securityState': 'secure',
    'certificateSecurityState': {
      'protocol': 'TLS 1.3',
      'keyExchange': '',
      'keyExchangeGroup': 'X25519MLKEM768',
      'cipher': 'AES_128_GCM',
      'certificate': <String>[],
      'subjectName': 'example.com',
      'issuer': 'Example CA',
      'validFrom': 1700000000,
      'validTo': 1900000000,
      'certificateNetworkError': null,
      'certificateHasWeakSignature': false,
      'certificateHasSha1Signature': false,
      'obsoleteSslProtocol': false,
      'obsoleteSslKeyExchange': false,
      'obsoleteSslCipher': false,
      'obsoleteSslSignature': false,
      ...extra,
    },
    'securityStateIssueIds': issues,
  },
};

ConnectionView _view(String url, Object? params, {bool loading = false}) =>
    connectionView(url: url, state: parseVisibleSecurityState(params), loading: loading);

void main() {
  group('parseVisibleSecurityState', () {
    test('reads a plain-http report', () {
      final s = parseVisibleSecurityState(_http())!;
      expect(s.level, SecurityLevel.neutral);
      expect(s.issues, ['scheme-is-not-cryptographic']);
      expect(s.certificate, isNull);
    });

    test('reads a certificate-error report with the TLS facts and the chain', () {
      final s = parseVisibleSecurityState(_certError())!;
      expect(s.level, SecurityLevel.insecureBroken);
      final c = s.certificate!;
      expect(c.protocol, 'TLS 1.3');
      expect(c.keyExchangeGroup, 'X25519');
      expect(c.cipher, 'CHACHA20_POLY1305');
      expect(c.subjectName, 'localhost');
      expect(c.networkError, 'net::ERR_CERT_AUTHORITY_INVALID');
      expect(c.hasCertificateError, isTrue);
      expect(c.validFrom, DateTime.utc(2026, 12, 8, 5, 34, 4));
      expect(c.validTo!.isAfter(c.validFrom!), isTrue);
      expect(c.chain, hasLength(1));
      expect(s.issues, ['ran-content-with-cert-error']);
    });

    test('anything that is not the expected shape is null, never an exception', () {
      for (final bad in <Object?>[null, 5, 'x', [], {}, {'visibleSecurityState': 3}, {'visibleSecurityState': []}]) {
        expect(parseVisibleSecurityState(bad), isNull, reason: '$bad');
      }
    });

    test('unknown levels become unknown, odd fields are ignored', () {
      final s = parseVisibleSecurityState({
        'visibleSecurityState': {'securityState': 'brand-new', 'securityStateIssueIds': 7, 'certificateSecurityState': 'x'},
      })!;
      expect(s.level, SecurityLevel.unknown);
      expect(s.issues, isEmpty);
      expect(s.certificate, isNull);
    });

    test('text from the network is cleaned and bounded', () {
      // Built from code points so no direction-changing character sits in this source file.
      final rlo = String.fromCharCode(0x202E); // right-to-left override
      final lri = String.fromCharCode(0x2066); // left-to-right isolate
      final zwsp = String.fromCharCode(0x200B); // zero-width space
      final nul = String.fromCharCode(0);
      final s = parseVisibleSecurityState({
        'visibleSecurityState': {
          'securityState': 'secure',
          'certificateSecurityState': {
            'subjectName': 'pay${rlo}pal.com$nul$zwsp${'a' * 1000}',
            'issuer': 'CA\n\tName',
            'protocol': 'TLS 1.3$lri',
          },
        },
      })!;
      final c = s.certificate!;
      expect(c.subjectName, startsWith('paypal.com'));
      expect(c.subjectName, isNot(contains(rlo)));
      expect(c.subjectName, isNot(contains(zwsp)));
      expect(c.subjectName, isNot(contains(nul)));
      expect(c.subjectName.length, lessThanOrEqualTo(256));
      expect(c.issuer, 'CAName');
      expect(c.protocol, 'TLS 1.3');
    });

    test('the certificate chain is bounded and bad entries are skipped', () {
      final good = base64.encode(List.filled(10, 1));
      final s = parseVisibleSecurityState({
        'visibleSecurityState': {
          'securityState': 'secure',
          'certificateSecurityState': {
            'certificate': [...List.filled(30, good), '%%%not base64%%%', 5, null, 'A' * 200000],
          },
        },
      })!;
      expect(s.certificate!.chain.length, lessThanOrEqualTo(8));
    });

    test('dates outside the plausible range are dropped', () {
      final s = parseVisibleSecurityState({
        'visibleSecurityState': {
          'securityState': 'secure',
          'certificateSecurityState': {'validFrom': -5, 'validTo': 1e30},
        },
      })!;
      expect(s.certificate!.validFrom, isNull);
      expect(s.certificate!.validTo, isNull);
    });

    test('random garbage never throws', () {
      final r = Random(7);
      Object? junk(int depth) {
        switch (r.nextInt(depth > 3 ? 4 : 7)) {
          case 0:
            return r.nextInt(1 << 31) - (1 << 30);
          case 1:
            return String.fromCharCodes(List.generate(r.nextInt(40), (_) => r.nextInt(0x2fff)));
          case 2:
            return r.nextBool();
          case 3:
            return null;
          case 4:
            return List.generate(r.nextInt(6), (_) => junk(depth + 1));
          default:
            return {
              for (final k in ['visibleSecurityState', 'securityState', 'certificateSecurityState', 'certificate', 'validTo', 'securityStateIssueIds', 'x'])
                if (r.nextBool()) k: junk(depth + 1),
            };
        }
      }

      for (var i = 0; i < 3000; i++) {
        expect(() => parseVisibleSecurityState(junk(0)), returnsNormally);
      }
    });
  });

  group('connectionView', () {
    test('plain http is "not secure", whatever the engine says', () {
      final v = _view('http://example.com/', _http());
      expect(v.kind, ConnectionKind.insecureHttp);
      expect(v.label, 'Connection not secure');
      expect(v.isWarning, isTrue);
      expect(connectionView(url: 'http://example.com/', state: null, loading: true).kind, ConnectionKind.insecureHttp);
    });

    test('a valid https connection is "secure" only when the engine says so', () {
      final v = _view('https://example.com/', _secure());
      expect(v.kind, ConnectionKind.secure);
      expect(v.label, 'Connection secure');
      expect(v.summary, contains('example.com'));
      expect(v.reasons, isEmpty);
      expect(v.isWarning, isFalse);
    });

    test('https with no report is checking while it loads and "not confirmed" after, never secure', () {
      final loading = connectionView(url: 'https://example.com/', state: null, loading: true);
      expect(loading.kind, ConnectionKind.checking);
      final done = connectionView(url: 'https://example.com/', state: null, loading: false);
      expect(done.kind, ConnectionKind.unverified);
      expect(done.label, 'Connection not confirmed');
      expect(done.label, isNot(contains('secure')));
    });

    test('a certificate error is "not secure" with the reason in words', () {
      final v = _view('https://localhost:1/', _certError());
      expect(v.kind, ConnectionKind.certificateError);
      expect(v.label, 'Connection not secure');
      expect(v.reasons, contains('The certificate was not issued by an authority this PC trusts.'));
      expect(v.reasons, contains('Content on this page was loaded despite a certificate error.'));
      expect(v.isWarning, isTrue);
    });

    test('mixed content makes a secure page "not fully secure"', () {
      final v = _view('https://example.com/', _secure(issues: ['displayed-mixed-content']));
      expect(v.kind, ConnectionKind.notFullySecure);
      expect(v.label, 'Connection not fully secure');
      expect(v.reasons.single, contains('without encryption'));
    });

    test('obsolete TLS and weak signatures are called out', () {
      final v = _view(
        'https://example.com/',
        _secure(extra: {'obsoleteSslProtocol': true, 'certificateHasSha1Signature': true}),
      );
      expect(v.kind, ConnectionKind.notFullySecure);
      expect(v.reasons, contains('The connection uses an outdated version of TLS.'));
      expect(v.reasons, contains('The certificate is signed with a weak algorithm.'));
    });

    test('a neutral https report is never called secure', () {
      final v = _view('https://example.com/', {
        'visibleSecurityState': {'securityState': 'neutral'},
      });
      expect(v.kind, ConnectionKind.notFullySecure);
      expect(v.reasons, isNotEmpty);
    });

    test('unknown issue ids are left out, not shown raw', () {
      final v = _view('https://example.com/', _secure(issues: ['totally-new-thing']));
      expect(v.kind, ConnectionKind.secure);
    });

    test('Cinder and other pages are internal, an empty address is none', () {
      expect(connectionView(url: 'cinder://newtab', state: null, loading: false).kind, ConnectionKind.internal);
      expect(connectionView(url: 'file:///a.txt', state: null, loading: false).kind, ConnectionKind.internal);
      expect(connectionView(url: '', state: null, loading: false).kind, ConnectionKind.none);
    });

    test('an unknown certificate error code still shows its code', () {
      expect(certificateErrorText('net::ERR_CERT_SOMETHING_NEW'), contains('ERR_CERT_SOMETHING_NEW'));
    });
  });

  test('the event it subscribes to is the one the parser reads', () {
    expect(kSecurityEvents, ['Security.visibleSecurityStateChanged']);
  });
}
