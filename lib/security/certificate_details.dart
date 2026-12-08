import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:saboor_browser/security/connection_security.dart' show cleanForDisplay;

/// The readable parts of a server certificate, for the site panel's certificate
/// view.
///
/// The bytes come from the network (through the engine), so this is a small
/// strict DER reader: every read is bounds-checked, nesting is a fixed number of
/// levels, counts are capped, text is cleaned for display, and anything
/// unexpected gives null or an empty field. It reads; it never verifies. Whether
/// the certificate is trusted is the engine's call, shown separately.

/// A distinguished name (a certificate's subject or issuer).
class CertName {
  const CertName({
    this.commonName = '',
    this.organization = '',
    this.organizationalUnit = '',
    this.country = '',
    this.locality = '',
    this.state = '',
  });

  final String commonName;
  final String organization;
  final String organizationalUnit;
  final String country;
  final String locality;
  final String state;

  bool get isEmpty =>
      commonName.isEmpty &&
      organization.isEmpty &&
      organizationalUnit.isEmpty &&
      country.isEmpty &&
      locality.isEmpty &&
      state.isEmpty;

  /// "Organization (Common name)" style one-liner.
  String get summary {
    if (organization.isNotEmpty && commonName.isNotEmpty) return '$organization ($commonName)';
    if (organization.isNotEmpty) return organization;
    return commonName;
  }
}

class CertificateDetails {
  const CertificateDetails({
    required this.subject,
    required this.issuer,
    required this.serialNumber,
    required this.notBefore,
    required this.notAfter,
    required this.subjectAltNames,
    required this.sha256Fingerprint,
  });

  final CertName subject;
  final CertName issuer;

  /// Colon-separated hex, as other browsers show it.
  final String serialNumber;
  final DateTime? notBefore;
  final DateTime? notAfter;

  /// DNS names, IP addresses, e-mail addresses and URIs the certificate names.
  final List<String> subjectAltNames;

  /// SHA-256 of the whole certificate, colon-separated upper-case hex.
  final String sha256Fingerprint;

  bool get selfSigned =>
      !subject.isEmpty &&
      subject.commonName == issuer.commonName &&
      subject.organization == issuer.organization;
}

const int _maxElements = 512;
const int _maxSans = 100;

class _Tlv {
  const _Tlv(this.tag, this.start, this.end);
  final int tag;
  final int start;
  final int end;
}

class _Der {
  _Der(this.b);
  final Uint8List b;

  /// The element starting at [pos] that must end by [limit], or null.
  _Tlv? read(int pos, int limit) {
    if (pos < 0 || limit > b.length || pos + 2 > limit) return null;
    final tag = b[pos];
    if (tag & 0x1f == 0x1f) return null; // multi-byte tags do not occur here
    var p = pos + 1;
    var len = b[p++];
    if (len & 0x80 != 0) {
      final n = len & 0x7f;
      if (n == 0 || n > 3 || p + n > limit) return null;
      len = 0;
      for (var i = 0; i < n; i++) {
        len = (len << 8) | b[p++];
      }
    }
    if (len < 0 || p + len > limit) return null;
    return _Tlv(tag, p, p + len);
  }

  /// The direct children of a constructed element, or null if malformed.
  List<_Tlv>? children(_Tlv parent) {
    final out = <_Tlv>[];
    var p = parent.start;
    while (p < parent.end) {
      if (out.length >= _maxElements) return null;
      final t = read(p, parent.end);
      if (t == null) return null;
      out.add(t);
      p = t.end;
    }
    return out;
  }

  Uint8List bytes(_Tlv t) => Uint8List.sublistView(b, t.start, t.end);
}

bool _oidIs(Uint8List oid, List<int> expected) {
  if (oid.length != expected.length) return false;
  for (var i = 0; i < oid.length; i++) {
    if (oid[i] != expected[i]) return false;
  }
  return true;
}

const _oidCn = [0x55, 0x04, 0x03];
const _oidC = [0x55, 0x04, 0x06];
const _oidL = [0x55, 0x04, 0x07];
const _oidSt = [0x55, 0x04, 0x08];
const _oidO = [0x55, 0x04, 0x0a];
const _oidOu = [0x55, 0x04, 0x0b];
const _oidSan = [0x55, 0x1d, 0x11];

String _text(int tag, Uint8List v) {
  try {
    return switch (tag) {
      0x0c => cleanForDisplay(utf8.decode(v, allowMalformed: true)),
      0x1e => cleanForDisplay(_bmp(v)),
      0x13 || 0x16 || 0x14 || 0x1a || 0x12 => cleanForDisplay(latin1.decode(v)),
      _ => '',
    };
  } catch (_) {
    return '';
  }
}

String _bmp(Uint8List v) {
  final units = <int>[];
  for (var i = 0; i + 1 < v.length; i += 2) {
    units.add((v[i] << 8) | v[i + 1]);
  }
  return String.fromCharCodes(units);
}

CertName _name(_Der d, _Tlv name) {
  final fields = <String, String>{};
  final rdns = d.children(name);
  if (rdns == null) return const CertName();
  for (final rdn in rdns) {
    if (rdn.tag != 0x31) continue;
    final atvs = d.children(rdn);
    if (atvs == null) continue;
    for (final atv in atvs) {
      if (atv.tag != 0x30) continue;
      final parts = d.children(atv);
      if (parts == null || parts.length != 2 || parts[0].tag != 0x06) continue;
      final oid = d.bytes(parts[0]);
      final value = _text(parts[1].tag, d.bytes(parts[1]));
      if (value.isEmpty) continue;
      final key = _oidIs(oid, _oidCn)
          ? 'cn'
          : _oidIs(oid, _oidO)
          ? 'o'
          : _oidIs(oid, _oidOu)
          ? 'ou'
          : _oidIs(oid, _oidC)
          ? 'c'
          : _oidIs(oid, _oidL)
          ? 'l'
          : _oidIs(oid, _oidSt)
          ? 'st'
          : null;
      // The first value of each kind wins.
      if (key != null) fields.putIfAbsent(key, () => value);
    }
  }
  return CertName(
    commonName: fields['cn'] ?? '',
    organization: fields['o'] ?? '',
    organizationalUnit: fields['ou'] ?? '',
    country: fields['c'] ?? '',
    locality: fields['l'] ?? '',
    state: fields['st'] ?? '',
  );
}

DateTime? _time(_Der d, _Tlv t) {
  if (t.tag != 0x17 && t.tag != 0x18) return null;
  final s = latin1.decode(d.bytes(t), allowInvalid: true);
  final m = t.tag == 0x17
      ? RegExp(r'^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?Z$').firstMatch(s)
      : RegExp(r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?Z$').firstMatch(s);
  if (m == null) return null;
  var year = int.parse(m.group(1)!);
  if (t.tag == 0x17) year += year < 50 ? 2000 : 1900;
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  final hour = int.parse(m.group(4)!);
  final minute = int.parse(m.group(5)!);
  final second = int.parse(m.group(6) ?? '0');
  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 60) {
    return null;
  }
  return DateTime.utc(year, month, day, hour, minute, second);
}

String _hex(Iterable<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');

String _ip(Uint8List v) {
  if (v.length == 4) return v.join('.');
  if (v.length == 16) {
    final groups = <String>[];
    for (var i = 0; i < 16; i += 2) {
      groups.add(((v[i] << 8) | v[i + 1]).toRadixString(16));
    }
    return groups.join(':');
  }
  return '';
}

List<String> _sans(_Der d, _Tlv extensions) {
  final out = <String>[];
  final list = d.children(extensions);
  if (list == null || list.isEmpty || list.first.tag != 0x30) return out;
  final exts = d.children(list.first);
  if (exts == null) return out;
  for (final ext in exts) {
    if (ext.tag != 0x30) continue;
    final parts = d.children(ext);
    if (parts == null || parts.length < 2 || parts.first.tag != 0x06) continue;
    if (!_oidIs(d.bytes(parts.first), _oidSan)) continue;
    final value = parts.last;
    if (value.tag != 0x04) continue;
    final inner = d.read(value.start, value.end);
    if (inner == null || inner.tag != 0x30) continue;
    final names = d.children(inner);
    if (names == null) continue;
    for (final n in names) {
      if (out.length >= _maxSans) return out;
      final v = d.bytes(n);
      final text = switch (n.tag) {
        0x82 || 0x81 || 0x86 => cleanForDisplay(latin1.decode(v, allowInvalid: true)),
        0x87 => _ip(v),
        _ => '',
      };
      if (text.isNotEmpty) out.add(text);
    }
  }
  return out;
}

/// Reads the readable fields of the DER certificate [der], or returns null if it
/// is not a certificate this reader understands. Never throws.
CertificateDetails? parseCertificate(Uint8List der) {
  try {
    if (der.isEmpty || der.length > 64 * 1024) return null;
    final d = _Der(der);
    final cert = d.read(0, der.length);
    if (cert == null || cert.tag != 0x30) return null;
    final top = d.children(cert);
    if (top == null || top.isEmpty || top.first.tag != 0x30) return null;
    final tbs = d.children(top.first);
    if (tbs == null) return null;

    var i = 0;
    if (i < tbs.length && tbs[i].tag == 0xa0) i++; // version
    if (tbs.length < i + 6) return null;
    final serial = tbs[i++];
    if (serial.tag != 0x02) return null;
    i++; // signature algorithm
    final issuer = tbs[i++];
    final validity = tbs[i++];
    final subject = tbs[i++];
    if (issuer.tag != 0x30 || validity.tag != 0x30 || subject.tag != 0x30) return null;

    DateTime? notBefore;
    DateTime? notAfter;
    final times = d.children(validity);
    if (times != null && times.length == 2) {
      notBefore = _time(d, times[0]);
      notAfter = _time(d, times[1]);
    }

    var serialBytes = d.bytes(serial).toList();
    if (serialBytes.length > 1 && serialBytes.first == 0) serialBytes = serialBytes.sublist(1);
    if (serialBytes.length > 20) serialBytes = serialBytes.sublist(0, 20);

    var sans = const <String>[];
    for (final t in tbs.skip(i)) {
      if (t.tag == 0xa3) {
        sans = _sans(d, t);
        break;
      }
    }

    return CertificateDetails(
      subject: _name(d, subject),
      issuer: _name(d, issuer),
      serialNumber: _hex(serialBytes),
      notBefore: notBefore,
      notAfter: notAfter,
      subjectAltNames: sans,
      sha256Fingerprint: _hex(sha256.convert(der).bytes),
    );
  } catch (_) {
    return null;
  }
}
