import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:saboor_browser/network/native_https.dart';
import 'package:saboor_browser/network/pq_http_client.dart';
import 'package:saboor_browser/security/filter_lists.dart';
import 'package:saboor_browser/services/update_service.dart';
import 'package:saboor_browser/utils/app_info.dart';

/// Builds the byte format the Rust side returns (see rust/src/secure_http/ffi.rs).
Uint8List envelope(Map<String, Object?> meta, [List<int> body = const []]) {
  final m = utf8.encode(jsonEncode(meta));
  final out = BytesBuilder()
    ..add((ByteData(4)..setUint32(0, m.length, Endian.big)).buffer.asUint8List())
    ..add(m)
    ..add(body);
  return out.toBytes();
}

Map<String, Object?> okMeta({
  int status = 200,
  List<List<String>> headers = const [],
  String kx = 'X25519MLKEM768',
  bool pq = true,
  String version = 'TLS 1.3',
}) =>
    {
      'ok': true,
      'status': status,
      'headers': headers,
      'tls': {'version': version, 'keyExchange': kx, 'postQuantum': pq},
    };

NativeHttpsResponse reply(
  int status,
  String body, {
  List<(String, String)> headers = const [],
  String kx = 'X25519MLKEM768',
  bool pq = true,
}) =>
    NativeHttpsResponse(
      status: status,
      headers: headers,
      body: Uint8List.fromList(utf8.encode(body)),
      tlsVersion: 'TLS 1.3',
      keyExchange: kx,
      postQuantum: pq,
    );

class FakeTransport implements NativeTransport {
  FakeTransport(this.handler);
  final Future<NativeHttpsResponse> Function(NativeHttpsRequest) handler;
  final List<NativeHttpsRequest> seen = [];

  @override
  Future<NativeHttpsResponse> send(NativeHttpsRequest request) {
    seen.add(request);
    return handler(request);
  }
}

NativeHttpsException failure(NativeErrorCode c) => NativeHttpsException(c, 'x');

void main() {
  group('native reply format', () {
    test('a success reply is decoded', () {
      final r = decodeEnvelope(envelope(
        okMeta(headers: [
          ['Content-Type', 'text/plain'],
          ['Set-Cookie', 'a=1'],
          ['set-cookie', 'b=2'],
        ]),
        utf8.encode('hello'),
      ));
      expect(r.status, 200);
      expect(utf8.decode(r.body), 'hello');
      expect(r.keyExchange, 'X25519MLKEM768');
      expect(r.postQuantum, isTrue);
      expect(r.tlsVersion, 'TLS 1.3');
      expect(r.header('content-type'), 'text/plain');
      expect(r.header('SET-COOKIE'), 'a=1, b=2');
      expect(r.header('missing'), isNull);
    });

    test('a classical connection is reported as not post-quantum', () {
      final r = decodeEnvelope(envelope(okMeta(kx: 'X25519', pq: false)));
      expect(r.postQuantum, isFalse);
      expect(r.keyExchange, 'X25519');
    });

    test('a failure reply becomes an exception with the matching code', () {
      for (final c in NativeErrorCode.values) {
        if (c == NativeErrorCode.unavailable) continue;
        expect(
          () => decodeEnvelope(envelope({'ok': false, 'code': c.value, 'message': 'm'})),
          throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', c)),
        );
      }
      expect(
        () => decodeEnvelope(envelope({'ok': false, 'code': 999})),
        throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', NativeErrorCode.internal)),
      );
    });

    test('malformed replies are rejected, never half-read', () {
      final cases = <Uint8List>[
        Uint8List(0),
        Uint8List.fromList([0, 0, 0]),
        Uint8List.fromList([0, 0, 0, 200, 1, 2]), // meta length beyond the buffer
        Uint8List.fromList([0, 0, 0, 3, 110, 111, 116]), // "not" is not JSON
        envelope({'ok': true}),
        envelope({...okMeta(), 'status': 'x'}),
        envelope({...okMeta(), 'headers': [['only-name']]}),
        envelope({...okMeta(), 'tls': {'version': 1}}),
        envelope({...okMeta(), 'tls': 'x'}),
      ];
      for (final c in cases) {
        expect(
          () => decodeEnvelope(c),
          throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', NativeErrorCode.internal)),
        );
      }
    });

    test('the request head carries every field the native side checks', () {
      final head = jsonDecode(utf8.decode(encodeRequestHead(NativeHttpsRequest(
        url: 'https://example.com/a?b=1',
        method: 'POST',
        headers: const [('Authorization', 'Bearer t')],
        timeout: const Duration(seconds: 7),
        maxResponseBytes: 1234,
        tls13Only: false,
        requirePostQuantum: true,
      )))) as Map;
      expect(head['method'], 'POST');
      expect(head['url'], 'https://example.com/a?b=1');
      expect(head['headers'], [
        ['Authorization', 'Bearer t'],
      ]);
      expect(head['timeoutMs'], 7000);
      expect(head['maxResponseBytes'], 1234);
      expect(head['tls13Only'], false);
      expect(head['requirePostQuantum'], true);
      // Exactly the fields the Rust side accepts (it refuses unknown ones).
      expect(
        (head.keys.toSet()),
        {'method', 'url', 'headers', 'timeoutMs', 'maxResponseBytes', 'tls13Only', 'requirePostQuantum'},
      );
    });

    test('the body is not part of the JSON head', () {
      final head = utf8.decode(encodeRequestHead(NativeHttpsRequest(
        url: 'https://example.com/',
        body: Uint8List.fromList(utf8.encode('SECRET-BODY')),
      )));
      expect(head.contains('SECRET-BODY'), isFalse);
    });
  });

  group('transports', () {
    test('the native library missing means "unavailable"', () async {
      final t = FfiTransport(libraryPath: 'definitely_not_a_library_cinder.dll');
      await expectLater(
        t.send(NativeHttpsRequest(url: 'https://example.com/')),
        throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', NativeErrorCode.unavailable)),
      );
    });

    test('fallback is used only when the native library is missing', () async {
      final fallback = FakeTransport((_) async => reply(200, 'weak', kx: 'system TLS', pq: false));
      final missing = FakeTransport((_) async => throw failure(NativeErrorCode.unavailable));
      final r = await FallbackTransport(missing, fallback).send(NativeHttpsRequest(url: 'https://example.com/'));
      expect(utf8.decode(r.body), 'weak');
      expect(r.postQuantum, isFalse);

      // A certificate problem, a blocked address or a refusal to send over a
      // classical link must NOT be retried over the weaker client.
      for (final code in [
        NativeErrorCode.certificateInvalid,
        NativeErrorCode.blockedAddress,
        NativeErrorCode.postQuantumRequired,
        NativeErrorCode.tls,
        NativeErrorCode.timeout,
      ]) {
        final fb = FakeTransport((_) async => reply(200, 'weak'));
        final primary = FakeTransport((_) async => throw failure(code));
        await expectLater(
          FallbackTransport(primary, fb).send(NativeHttpsRequest(url: 'https://example.com/')),
          throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', code)),
        );
        expect(fb.seen, isEmpty, reason: '$code must not fall back');
      }
    });

    test('the system-TLS fallback refuses http and post-quantum-only requests', () async {
      const t = DartIoTransport();
      for (final url in ['http://example.com/', 'ftp://example.com/', 'https://user:pw@example.com/', 'not a url']) {
        await expectLater(
          t.send(NativeHttpsRequest(url: url)),
          throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', NativeErrorCode.invalidRequest)),
          reason: url,
        );
      }
      await expectLater(
        t.send(NativeHttpsRequest(url: 'https://example.com/', requirePostQuantum: true)),
        throwsA(isA<NativeHttpsException>().having((e) => e.code, 'code', NativeErrorCode.postQuantumRequired)),
      );
    });

    test('SecureNetwork remembers what each host negotiated, with a cap', () async {
      final net = SecureNetwork.instance..reset();
      addTearDown(net.reset);
      net.useTransport(FakeTransport((r) async {
        final pq = !r.url.contains('classic');
        return reply(200, '', kx: pq ? 'X25519MLKEM768' : 'X25519', pq: pq);
      }));
      await net.send(NativeHttpsRequest(url: 'https://pq.example/'));
      await net.send(NativeHttpsRequest(url: 'https://classic.example/'));
      expect(net.lastObservation('PQ.example')!.postQuantum, isTrue);
      expect(net.lastObservation('classic.example')!.keyExchange, 'X25519');
      expect(net.lastObservation('never.example'), isNull);

      for (var i = 0; i < 200; i++) {
        await net.send(NativeHttpsRequest(url: 'https://h$i.example/'));
      }
      expect(net.observations.length, lessThanOrEqualTo(64));
      expect(net.lastObservation('h199.example'), isNotNull);
    });
  });

  group('PqHttpClient (what Supabase uses)', () {
    test('a request goes out with its body and without headers the transport owns', () async {
      final t = FakeTransport((_) async => reply(
            201,
            '{"ok":1}',
            headers: const [('Content-Type', 'application/json'), ('Set-Cookie', 'a=1'), ('set-cookie', 'b=2')],
          ));
      final net = SecureNetwork.instance..reset();
      addTearDown(net.reset);
      net.useTransport(t);
      final client = PqHttpClient();
      final res = await client.post(
        Uri.parse('https://x.supabase.co/auth/v1/token?grant_type=password'),
        headers: {
          'apikey': 'k',
          'Authorization': 'Bearer abc',
          'Content-Type': 'application/json',
          'Cookie': 'session=1',
          'Host': 'evil.example',
          'Content-Length': '999',
          'Connection': 'keep-alive',
          'Accept-Encoding': 'gzip',
        },
        body: '{"email":"a@b.c"}',
      );
      expect(res.statusCode, 201);
      expect(res.body, '{"ok":1}');
      expect(res.headers['set-cookie'], 'a=1, b=2');

      final sent = t.seen.single;
      expect(sent.method, 'POST');
      expect(sent.url, 'https://x.supabase.co/auth/v1/token?grant_type=password');
      expect(utf8.decode(sent.body), '{"email":"a@b.c"}');
      final names = sent.headers.map((h) => h.$1.toLowerCase()).toSet();
      expect(names, containsAll(['apikey', 'authorization', 'content-type']));
      expect(names.intersection({'cookie', 'host', 'content-length', 'connection', 'accept-encoding'}), isEmpty);
      expect(sent.tls13Only, isFalse);
      expect(sent.requirePostQuantum, isFalse);
    });

    test('requirePostQuantum is passed through to the transport', () async {
      final t = FakeTransport((_) async => reply(200, ''));
      final net = SecureNetwork.instance..reset();
      addTearDown(net.reset);
      net.useTransport(t);
      await PqHttpClient(requirePostQuantum: true).get(Uri.parse('https://example.com/'));
      expect(t.seen.single.requirePostQuantum, isTrue);
    });

    test('a redirect is returned, not followed', () async {
      final t = FakeTransport((_) async => reply(302, '', headers: const [('Location', 'http://evil.example/')]));
      final net = SecureNetwork.instance..reset();
      addTearDown(net.reset);
      net.useTransport(t);
      final req = http.Request('GET', Uri.parse('https://example.com/'));
      final res = await PqHttpClient().send(req);
      expect(res.statusCode, 302);
      expect(res.isRedirect, isTrue);
      expect(res.headers['location'], 'http://evil.example/');
      expect(t.seen.length, 1, reason: 'no second request');
    });

    test('a native failure becomes a ClientException that carries no request data', () async {
      final net = SecureNetwork.instance..reset();
      addTearDown(net.reset);
      net.useTransport(FakeTransport((_) async => throw const NativeHttpsException(
            NativeErrorCode.certificateInvalid,
            'certificate: UnknownIssuer',
          )));
      await expectLater(
        PqHttpClient().post(
          Uri.parse('https://example.com/'),
          headers: {'Authorization': 'Bearer TOP-SECRET'},
          body: 'password=hunter2',
        ),
        throwsA(isA<http.ClientException>().having(
          (e) => e.message,
          'message',
          allOf(contains('certificateInvalid'), isNot(contains('TOP-SECRET')), isNot(contains('hunter2'))),
        )),
      );
    });
  });

  group('UpdateService', () {
    String release(String tag, {String? url, bool draft = false}) => jsonEncode({
          'tag_name': tag,
          'html_url': url ?? 'https://github.com/$kRepoOwner/$kRepoName/releases/tag/$tag',
          'draft': draft,
          'prerelease': false,
          'body': 'notes',
        });

    test('asks the GitHub releases API and reports a newer version', () async {
      NativeHttpsRequest? sent;
      final info = await UpdateService(send: (r) async {
        sent = r;
        return reply(200, release('v999.0.0'));
      }).check();
      expect(info?.version, '999.0.0');
      expect(sent!.url, 'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest');
      expect(sent!.method, 'GET');
      expect(sent!.headers.map((h) => h.$1), containsAll(['Accept', 'User-Agent']));
      expect(sent!.maxResponseBytes, UpdateService.maxBodyBytes);
    });

    test('answers null for errors, other statuses and look-alike release pages', () async {
      expect(await UpdateService(send: (_) async => reply(404, '{}')).check(), isNull);
      expect(await UpdateService(send: (_) async => throw failure(NativeErrorCode.timeout)).check(), isNull);
      expect(await UpdateService(send: (_) async => throw StateError('boom')).check(), isNull);
      expect(await UpdateService(send: (_) async => reply(200, 'not json')).check(), isNull);
      expect(await UpdateService(send: (_) async => reply(200, release('v1.0.0'))).check(), isNull);
      final other = release('v999.0.0', url: 'https://evil.example/$kRepoOwner/$kRepoName/releases/x');
      expect(await UpdateService(send: (_) async => reply(200, other)).check(), isNull);
    });
  });

  group('FilterLists download', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('cinder_filters_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('lists are fetched through the secure transport and cached', () async {
      final urls = <String>[];
      final lists = FilterLists(
        cacheDir: dir,
        send: (r) async {
          urls.add(r.url);
          return reply(200, '||ads.example^\n');
        },
      );
      expect(await lists.refreshIfStale(), isTrue);
      expect(urls.toSet(), {...FilterLists.adLists.values, FilterLists.malwareUrl});
      for (final name in [...FilterLists.adLists.keys, FilterLists.malwareFile]) {
        expect(File('${dir.path}\\$name').readAsStringSync(), '||ads.example^\n');
      }
      // Fresh files are not fetched again.
      urls.clear();
      expect(await lists.refreshIfStale(), isFalse);
      expect(urls, isEmpty);
    });

    test('a failed or refused download keeps whatever was cached', () async {
      for (final fail in <Future<NativeHttpsResponse> Function(NativeHttpsRequest)>[
        (_) async => reply(500, 'error'),
        (_) async => throw failure(NativeErrorCode.tooLarge),
        (_) async => throw failure(NativeErrorCode.certificateInvalid),
        (_) async => reply(200, ''),
      ]) {
        final d = Directory.systemTemp.createTempSync('cinder_filters_x');
        addTearDown(() => d.deleteSync(recursive: true));
        expect(await FilterLists(cacheDir: d, send: fail).refreshIfStale(), isFalse);
        expect(d.listSync(), isEmpty);
      }
    });

    test('the download size limit is the one the native client enforces', () async {
      NativeHttpsRequest? seen;
      await FilterLists(
        cacheDir: dir,
        send: (r) async {
          seen = r;
          return reply(200, 'x');
        },
      ).refreshIfStale();
      expect(seen!.maxResponseBytes, FilterLists.maxBytes);
    });
  });
}
