import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/certificate_details.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/security/cookie_summary.dart';
import 'package:saboor_browser/security/tab_security.dart';

import 'support/cdp_websocket.dart';
import 'support/page_scoped_cdp.dart';

/// Real headless Chrome (the engine family WebView2 is built on) against a
/// local http server and a local https server with a self-signed certificate:
/// the security report, the certificate it carries, and the re-ask Cinder does
/// when a tab moves to another origin. Skipped when Chrome or openssl is absent.
String? _chromePath() {
  const candidates = [
    r'C:\Program Files\Google\Chrome\Application\chrome.exe',
    r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
    '/usr/bin/google-chrome',
    '/usr/bin/chromium',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  ];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

bool _hasOpenssl() {
  try {
    return Process.runSync('openssl', ['version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

Uint8List _pemToDer(String pem) => base64.decode(pem.replaceAll(RegExp(r'-----[A-Z ]+-----|\s'), ''));

void main() {
  final chrome = _chromePath();
  final skip = chrome == null
      ? 'Chrome is not installed'
      : (!_hasOpenssl() ? 'openssl is not installed' : null);
  late Directory tmp;
  late Process proc;
  late CdpConnection cdp;
  late PageScopedCdp page;
  late HttpServer http;
  late HttpServer https;
  late Uint8List serverDer;
  late TabSecurity sec;

  Future<void> until(bool Function() ok, {String? what, Duration timeout = const Duration(seconds: 10)}) async {
    final end = DateTime.now().add(timeout);
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('timed out waiting for ${what ?? 'condition'}');
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  /// Navigates the way the app sees it: the engine navigates, the tab's address
  /// follows.
  Future<void> goTo(String url) async {
    await page.send('Page.navigate', {'url': url});
    sec.pageUrlChanged(url);
  }

  setUpAll(() async {
    if (skip != null) return;
    // The widget-test binding answers every HTTP request with 400; this test
    // talks to a real browser and servers on loopback.
    HttpOverrides.global = null;
    tmp = Directory.systemTemp.createTempSync('cinder_sec_');
    final cnf = File('${tmp.path}/san.cnf')
      ..writeAsStringSync('''
[req]
distinguished_name=dn
x509_extensions=v3
prompt=no
[dn]
CN=localhost
O=Cinder Test Org
[v3]
subjectAltName=DNS:localhost,IP:127.0.0.1
''');
    final gen = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes',
      '-keyout', '${tmp.path}/key.pem',
      '-out', '${tmp.path}/cert.pem',
      '-days', '2', '-config', cnf.path,
    ]);
    if (gen.exitCode != 0) fail('openssl failed: ${gen.stderr}');
    serverDer = _pemToDer(File('${tmp.path}/cert.pem').readAsStringSync());

    final ctx = SecurityContext()
      ..useCertificateChain('${tmp.path}/cert.pem')
      ..usePrivateKey('${tmp.path}/key.pem');
    https = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    for (final s in [https, http]) {
      s.listen((r) {
        r.response
          ..headers.contentType = ContentType.html
          ..write('<!doctype html><title>t</title><body>hello');
        unawaited(r.response.close());
      });
    }

    final port = 9650 + Random().nextInt(150);
    proc = await Process.start(chrome!, [
      '--headless=new',
      '--remote-debugging-port=$port',
      '--user-data-dir=${tmp.path}/profile',
      '--no-first-run',
      '--no-default-browser-check',
      '--ignore-certificate-errors',
      'about:blank',
    ]);
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    CdpConnection? c;
    for (var i = 0; i < 60 && c == null; i++) {
      c = await CdpConnection.connect(port);
      if (c == null) await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    cdp = c!;
    final targets = await cdp.send('Target.getTargets');
    final target = (targets['targetInfos'] as List).cast<Map>().firstWhere((t) => t['type'] == 'page');
    final att = await cdp.send('Target.attachToTarget', {'targetId': target['targetId'], 'flatten': true});
    page = PageScopedCdp(cdp, att['sessionId'] as String);
  });

  setUp(() {
    sec = TabSecurity();
  });
  tearDown(() => sec.dispose());

  tearDownAll(() async {
    if (skip != null) return;
    await cdp.close();
    proc.kill();
    await https.close(force: true);
    await http.close(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('Security.enable alone delivers the current state', skip: skip, () async {
    await sec.attach(page);
    await until(() => sec.state != null, what: 'first report');
    expect(sec.state!.level, isNot(SecurityLevel.secure)); // about:blank is not https
  });

  test('a plain-http page: reported as not cryptographic, shown as not secure', skip: skip, () async {
    await sec.attach(page);
    final url = 'http://127.0.0.1:${http.port}/';
    await goTo(url);
    await until(
      () => sec.state?.issues.contains('scheme-is-not-cryptographic') ?? false,
      what: 'http report',
    );
    final v = connectionView(url: url, state: sec.state, loading: false);
    expect(v.kind, ConnectionKind.insecureHttp);
  });

  test('a self-signed https page: certificate error, TLS facts and the real certificate', skip: skip, () async {
    await sec.attach(page);
    final url = 'https://localhost:${https.port}/';
    await goTo(url);
    await until(() => sec.state?.certificate?.hasCertificateError ?? false, what: 'cert-error report');

    final state = sec.state!;
    final cert = state.certificate!;
    expect(state.level, SecurityLevel.insecureBroken);
    expect(cert.networkError, 'net::ERR_CERT_AUTHORITY_INVALID');
    expect(cert.protocol, startsWith('TLS 1.'));
    expect(cert.cipher, isNotEmpty);
    expect(cert.subjectName, 'localhost');
    expect(cert.validTo!.isAfter(DateTime.now().toUtc()), isTrue);

    // What the user would see.
    final v = connectionView(url: url, state: state, loading: false);
    expect(v.kind, ConnectionKind.certificateError);
    expect(v.label, 'Connection not secure');
    expect(v.reasons, contains('The certificate was not issued by an authority this PC trusts.'));

    // The DER the engine passes on is the server's certificate, and our reader
    // understands it.
    expect(cert.chain, isNotEmpty);
    final read = parseCertificate(cert.chain.first)!;
    final expected = parseCertificate(serverDer)!;
    expect(read.sha256Fingerprint, expected.sha256Fingerprint);
    expect(read.subject.commonName, 'localhost');
    expect(read.subject.organization, 'Cinder Test Org');
    expect(read.subjectAltNames, containsAll(['localhost', '127.0.0.1']));
    expect(read.selfSigned, isTrue);
  });

  test('moving to another origin never shows the old report, and the re-ask restores the new one', skip: skip, () async {
    await sec.attach(page);
    await goTo('https://localhost:${https.port}/');
    await until(() => sec.state?.certificate?.hasCertificateError ?? false, what: 'https report');

    // Now to the plain-http origin. The old (certificate-error) report must not
    // outlive the address change, and the state that comes back is the new page's.
    await goTo('http://127.0.0.1:${http.port}/');
    expect(sec.state, isNull, reason: 'the address changed: the https report is gone at once');
    await until(
      () => sec.state != null && sec.state!.certificate == null,
      what: 'http report after the re-ask',
    );
    expect(sec.state!.issues, contains('scheme-is-not-cryptographic'));
  });

  test('cookies: the real engine\'s Network.getCookies answer reads into a summary, without values', skip: skip, () async {
    final url = 'http://127.0.0.1:${http.port}/';
    await page.send('Network.setCookie', {'name': 'sid', 'value': 'SECRET-SESSION-VALUE', 'url': url, 'httpOnly': true});
    await page.send('Network.setCookie', {
      'name': 'pref',
      'value': 'SECRET-PREF-VALUE',
      'url': url,
      'expires': DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch / 1000,
    });
    final s = (await readCookieSummary(transport: page, url: '${url}some/page'))!;
    expect(s.total, 2);
    final byName = {for (final c in s.cookies) c.name: c};
    expect(byName['sid']!.session, isTrue);
    expect(byName['sid']!.httpOnly, isTrue);
    expect(byName['pref']!.session, isFalse);
    expect(byName['pref']!.expires!.isAfter(DateTime.now().toUtc()), isTrue);
    expect(byName['sid']!.domain, '127.0.0.1');
    expect(
      [for (final c in s.cookies) '${c.name}${c.domain}${c.path}${c.sameSite}'].join(),
      isNot(contains('SECRET')),
    );

    // A different origin does not see them.
    final other = await readCookieSummary(transport: page, url: 'http://localhost:${http.port}/');
    expect(other!.total, 0);

    await page.send('Network.deleteCookies', {'name': 'sid', 'domain': '127.0.0.1'});
    await page.send('Network.deleteCookies', {'name': 'pref', 'domain': '127.0.0.1'});
    expect((await readCookieSummary(transport: page, url: url))!.total, 0);
  });

  test('disable then enable re-sends the current state (what resync relies on)', skip: skip, () async {
    await sec.attach(page);
    await goTo('http://127.0.0.1:${http.port}/');
    await until(() => sec.state != null, what: 'report');
    var seen = 0;
    final sub = page.events.where((e) => e.method == 'Security.visibleSecurityStateChanged').listen((_) => seen++);
    await sec.resync();
    await until(() => seen > 0, what: 'a re-sent report');
    await sub.cancel();
    expect(sec.state, isNotNull);
  });
}
