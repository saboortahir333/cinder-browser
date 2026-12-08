import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/certificate_details.dart';

Uint8List _fixtureDer() {
  final pem = File('test/fixtures/self_signed_localhost.pem').readAsStringSync();
  final body = pem.replaceAll(RegExp(r'-----[A-Z ]+-----|\s'), '');
  return base64.decode(body);
}

// A tiny DER writer, to build certificates the way a hostile server might.
List<int> _len(int n) {
  if (n < 0x80) return [n];
  if (n < 0x100) return [0x81, n];
  return [0x82, n >> 8, n & 0xff];
}

List<int> _tlv(int tag, List<int> v) => [tag, ..._len(v.length), ...v];
List<int> _seq(List<List<int>> parts) => _tlv(0x30, parts.expand((e) => e).toList());
List<int> _oid(List<int> b) => _tlv(0x06, b);
List<int> _atv(List<int> oid, int strTag, List<int> value) => _tlv(0x31, _seq([_oid(oid), _tlv(strTag, value)]));
List<int> _name(List<List<int>> rdns) => _seq(rdns);
List<int> _time(String s) => _tlv(0x17, ascii.encode(s));

Uint8List _cert({
  List<int>? subject,
  List<int>? issuer,
  List<int>? extensions,
  List<int>? notBefore,
  List<int>? notAfter,
}) {
  final tbs = _seq([
    _tlv(0xa0, _tlv(0x02, [2])),
    _tlv(0x02, [0x00, 0x80, 0x01]),
    _seq([_oid([0x2a, 0x03])]),
    issuer ?? _name([_atv([0x55, 0x04, 0x03], 0x0c, utf8.encode('Issuer CA'))]),
    _seq([notBefore ?? _time('250101000000Z'), notAfter ?? _time('350101000000Z')]),
    subject ?? _name([_atv([0x55, 0x04, 0x03], 0x0c, utf8.encode('example.com'))]),
    _seq([]),
    if (extensions != null) _tlv(0xa3, extensions),
  ]);
  return Uint8List.fromList(_seq([tbs, _seq([_oid([0x2a, 0x03])]), _tlv(0x03, [0, 1, 2, 3])]));
}

void main() {
  group('a real certificate (openssl, self-signed)', () {
    final details = parseCertificate(_fixtureDer())!;

    test('names', () {
      expect(details.subject.commonName, 'localhost');
      expect(details.subject.organization, 'Cinder Test Org');
      expect(details.issuer.commonName, 'localhost');
      expect(details.selfSigned, isTrue);
      expect(details.subject.summary, 'Cinder Test Org (localhost)');
    });

    test('validity, serial and fingerprint match what openssl prints', () {
      expect(details.notBefore, DateTime.utc(2026, 12, 8, 5, 34, 4));
      expect(details.notAfter, DateTime.utc(2027, 1, 7, 5, 34, 4));
      expect(details.serialNumber, '2E:FE:0C:CE:C3:2F:D1:06:2F:C0:36:F5:7C:AE:D0:04:AF:7B:FB:CF');
      expect(
        details.sha256Fingerprint,
        '68:35:12:92:55:85:13:29:67:4B:AA:1E:5F:B2:49:7E:52:F3:39:87:6C:CE:EF:D7:9C:38:C9:7B:A7:AF:88:D6',
      );
    });

    test('alternative names: DNS and IP', () {
      expect(details.subjectAltNames, ['localhost', '*.cinder.test', '127.0.0.1']);
    });
  });

  group('hand-built certificates', () {
    test('reads names, UTCTime years either side of 2050, and a leading-zero serial', () {
      final d = parseCertificate(
        _cert(notBefore: _time('990101000000Z'), notAfter: _time('490101000000Z')),
      )!;
      expect(d.subject.commonName, 'example.com');
      expect(d.issuer.commonName, 'Issuer CA');
      expect(d.notBefore, DateTime.utc(1999));
      expect(d.notAfter, DateTime.utc(2049));
      expect(d.serialNumber, '80:01'); // the padding zero is not shown
      expect(d.selfSigned, isFalse);
    });

    test('a name cannot reorder the text around it (direction marks and controls are removed)', () {
      final rlo = String.fromCharCode(0x202E); // right-to-left override
      final nul = String.fromCharCode(0);
      final d = parseCertificate(
        _cert(
          subject: _name([_atv([0x55, 0x04, 0x03], 0x0c, utf8.encode('pay${rlo}pal.com$nul'))]),
        ),
      )!;
      expect(d.subject.commonName, 'paypal.com');
    });

    test('SAN entries of every kind are read, others are skipped', () {
      final san = _seq([
        _oid([0x55, 0x1d, 0x11]),
        _tlv(0x04, _seq([
          _tlv(0x82, ascii.encode('a.example.com')),
          _tlv(0x81, ascii.encode('me@example.com')),
          _tlv(0x86, ascii.encode('https://example.com/')),
          _tlv(0x87, [10, 0, 0, 1]),
          _tlv(0x87, List.filled(16, 0)..[15] = 1),
          _tlv(0x87, [1, 2, 3]), // wrong length: skipped
          _tlv(0xa4, [0]), // directoryName: not shown
        ])),
      ]);
      final d = parseCertificate(_cert(extensions: _seq([san])))!;
      expect(d.subjectAltNames, [
        'a.example.com',
        'me@example.com',
        'https://example.com/',
        '10.0.0.1',
        '0:0:0:0:0:0:0:1',
      ]);
    });

    test('a flood of names is capped', () {
      final names = [for (var i = 0; i < 400; i++) _tlv(0x82, ascii.encode('h$i.example.com'))];
      final san = _seq([_oid([0x55, 0x1d, 0x11]), _tlv(0x04, _seq(names))]);
      final d = parseCertificate(_cert(extensions: _seq([san])))!;
      expect(d.subjectAltNames.length, 100);
    });

    test('a bad time is null, not a crash', () {
      final d = parseCertificate(_cert(notBefore: _time('991399000000Z'), notAfter: _time('garbage')))!;
      expect(d.notBefore, isNull);
      expect(d.notAfter, isNull);
    });
  });

  group('hostile input', () {
    final real = _fixtureDer();

    test('empty, tiny, oversized and non-certificates give null', () {
      expect(parseCertificate(Uint8List(0)), isNull);
      expect(parseCertificate(Uint8List.fromList([0x30])), isNull);
      expect(parseCertificate(Uint8List.fromList([0x30, 0x03, 0x02, 0x01, 0x01])), isNull);
      expect(parseCertificate(Uint8List.fromList(utf8.encode('hello world'))), isNull);
      expect(parseCertificate(Uint8List(70 * 1024)), isNull);
    });

    test('a length that runs past the data is refused', () {
      final bad = Uint8List.fromList([0x30, 0x82, 0xff, 0xff, 0x30, 0x00]);
      expect(parseCertificate(bad), isNull);
    });

    test('every truncation of a real certificate is handled', () {
      for (var n = 0; n < real.length; n++) {
        expect(() => parseCertificate(Uint8List.sublistView(real, 0, n)), returnsNormally, reason: 'cut at $n');
        // A cut certificate is never read as a whole one.
        expect(parseCertificate(Uint8List.sublistView(real, 0, n)), isNull, reason: 'cut at $n');
      }
    });

    test('random byte changes never throw or hang', () {
      final r = Random(11);
      final sw = Stopwatch()..start();
      for (var i = 0; i < 4000; i++) {
        final m = Uint8List.fromList(real);
        for (var k = 0; k < 1 + r.nextInt(6); k++) {
          m[r.nextInt(m.length)] = r.nextInt(256);
        }
        expect(() => parseCertificate(m), returnsNormally);
      }
      expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    });

    test('random bytes never throw', () {
      final r = Random(5);
      for (var i = 0; i < 2000; i++) {
        final b = Uint8List.fromList(List.generate(r.nextInt(200), (_) => r.nextInt(256)));
        expect(() => parseCertificate(b), returnsNormally);
      }
    });
  });
}
