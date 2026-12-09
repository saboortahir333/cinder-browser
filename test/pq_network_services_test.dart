import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/browser/search_engines.dart';
import 'package:saboor_browser/network/native_https.dart';
import 'package:saboor_browser/services/favicon_service.dart';
import 'package:saboor_browser/services/search_suggest_service.dart';
import 'package:saboor_browser/services/weather_service.dart';

NativeHttpsResponse reply(
  int status,
  List<int> body, {
  List<(String, String)> headers = const [],
}) =>
    NativeHttpsResponse(
      status: status,
      headers: headers,
      body: Uint8List.fromList(body),
      tlsVersion: 'TLS 1.3',
      keyExchange: 'X25519MLKEM768',
      postQuantum: true,
    );

NativeHttpsResponse text(int status, String body) => reply(status, utf8.encode(body));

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

final List<int> pngBytes = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];

class MemPrefs implements WeatherPrefs {
  final Map<String, Object> values = {};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;
}

void main() {
  late SecureNetwork net;
  setUp(() => net = SecureNetwork.instance..reset());
  tearDown(() => net.reset());

  group('search suggestions go through the secure transport', () {
    test('the typed text is sent to the engine\'s own https endpoint, and answers are cached', () async {
      final t = FakeTransport((_) async => text(200, '["rust",["rust lang","rust book"]]'));
      net.useTransport(t);
      final svc = SearchSuggestService();
      final first = await svc.fetch(SearchEngines.google, 'rust');
      expect(first, ['rust lang', 'rust book']);
      final sent = t.seen.single;
      expect(sent.url, startsWith('https://suggestqueries.google.com/complete/search?'));
      expect(Uri.parse(sent.url).queryParameters['q'], 'rust');
      expect(sent.method, 'GET');
      expect(sent.maxResponseBytes, SearchSuggestService.maxBytes);
      expect(sent.requirePostQuantum, isFalse, reason: 'opportunistic, so suggestions never vanish');
      expect(sent.tls13Only, isFalse);
      expect(sent.body, isEmpty);
      // The same text again is answered from memory: nothing more is sent.
      expect(await svc.fetch(SearchEngines.google, 'RUST'), first);
      expect(t.seen.length, 1);
    });

    test('a refusal, a bad status or a failure gives an empty list', () async {
      for (final h in <Future<NativeHttpsResponse> Function(NativeHttpsRequest)>[
        (_) async => text(500, '[]'),
        (_) async => text(200, 'not json'),
        (_) async => throw failure(NativeErrorCode.certificateInvalid),
        (_) async => throw failure(NativeErrorCode.timeout),
        (_) async => throw StateError('boom'),
      ]) {
        net.useTransport(FakeTransport(h));
        expect(await SearchSuggestService().fetch(SearchEngines.duckDuckGo, 'abc'), isEmpty);
      }
    });

    test('an engine without a suggest address sends nothing', () async {
      final t = FakeTransport((_) async => text(200, '[]'));
      net.useTransport(t);
      const custom = SearchEngine(id: 'c', name: 'C', template: 'https://c.example/?q=%s', isCustom: true);
      expect(await SearchSuggestService().fetch(custom, 'abc'), isEmpty);
      expect(t.seen, isEmpty);
    });

    test('latest wins: an older answer is dropped', () async {
      final slow = Completer<NativeHttpsResponse>();
      var n = 0;
      net.useTransport(FakeTransport((_) {
        n++;
        return n == 1 ? slow.future : Future.value(text(200, '["b",["bee"]]'));
      }));
      final svc = SearchSuggestService();
      final older = svc.fetch(SearchEngines.google, 'a');
      final newer = await svc.fetch(SearchEngines.google, 'b');
      slow.complete(text(200, '["a",["ant"]]'));
      expect(newer, ['bee']);
      expect(await older, isEmpty);
    });

    test('an injected sender is used instead of the shared network (for tests)', () async {
      final seen = <String>[];
      final svc = SearchSuggestService(send: (r) async {
        seen.add(r.url);
        return text(200, '["q",["x"]]');
      });
      expect(await svc.fetch(SearchEngines.bing, 'q'), ['x']);
      expect(seen.single, startsWith('https://api.bing.com/'));
    });
  });

  group('weather goes through the secure transport', () {
    test('a city search sends only the city name to the geocoding host', () async {
      final t = FakeTransport((_) async => text(
            200,
            jsonEncode({
              'results': [
                {'name': 'Berlin', 'admin1': 'Berlin', 'country': 'Germany', 'latitude': 52.52, 'longitude': 13.41},
              ],
            }),
          ));
      net.useTransport(t);
      final found = await WeatherService(prefs: MemPrefs()).search('Berlin');
      expect(found.single.name, 'Berlin');
      final sent = t.seen.single;
      final uri = Uri.parse(sent.url);
      expect(uri.scheme, 'https');
      expect(uri.host, WeatherService.geocodeHost);
      expect(uri.queryParameters['name'], 'Berlin');
      expect(sent.maxResponseBytes, 64 * 1024);
      expect(sent.body, isEmpty);
      expect(sent.headers.map((h) => h.$1), containsAll(['Accept', 'User-Agent']));
    });

    test('the forecast request carries only rounded coordinates', () async {
      final t = FakeTransport((_) async => text(500, '{}'));
      net.useTransport(t);
      final svc = WeatherService(prefs: MemPrefs());
      await svc.refresh(force: true);
      final uri = Uri.parse(t.seen.single.url);
      expect(uri.host, WeatherService.forecastHost);
      expect(uri.queryParameters['latitude'], matches(RegExp(r'^-?\d+\.\d{2}$')));
      expect(uri.queryParameters['longitude'], matches(RegExp(r'^-?\d+\.\d{2}$')));
      expect(svc.status, WeatherStatus.failed, reason: 'a 500 is a failure, not a reading');
    });

    test('a bad status, a failure or garbage gives no result', () async {
      for (final h in <Future<NativeHttpsResponse> Function(NativeHttpsRequest)>[
        (_) async => text(503, '{}'),
        (_) async => text(200, 'not json'),
        (_) async => throw failure(NativeErrorCode.tooLarge),
        (_) async => throw failure(NativeErrorCode.blockedAddress),
      ]) {
        net.useTransport(FakeTransport(h));
        expect(await WeatherService(prefs: MemPrefs()).search('Paris'), isEmpty);
      }
    });
  });

  group('favicons', () {
    late FaviconService svc;
    setUp(() {
      svc = FaviconService.instance..clear();
      svc.fetchOverride = null;
    });
    tearDown(() => svc.clear());

    Future<void> load(String page, String icon) => svc.refresh(
          pageUrl: page,
          runScript: (_) async => '"$icon"',
        );

    test('a public https icon is fetched through the secure transport', () async {
      final t = FakeTransport((_) async => reply(200, pngBytes, headers: const [('Content-Type', 'image/png')]));
      net.useTransport(t);
      await load('https://www.example.com/', 'https://static.example.com/i.png');
      expect(svc.iconFor('example.com'), isNotNull);
      final sent = t.seen.single;
      expect(sent.url, 'https://static.example.com/i.png');
      expect(sent.headers.map((h) => h.$1), containsAll(['Accept', 'User-Agent']));
      expect(sent.maxResponseBytes, FaviconService.maxBytes);
      expect(sent.body, isEmpty);
    });

    test('a redirect to another https address is followed, one hop at a time', () async {
      final t = FakeTransport((r) async => r.url.endsWith('/old.png')
          ? reply(301, const [], headers: const [('Location', '/new.png')])
          : reply(200, pngBytes, headers: const [('Content-Type', 'image/png')]));
      net.useTransport(t);
      await load('https://example.com/', 'https://example.com/old.png');
      expect(svc.iconFor('example.com'), isNotNull);
      expect(t.seen.map((r) => r.url), ['https://example.com/old.png', 'https://example.com/new.png']);
    });

    test('a redirect from https down to http is refused', () async {
      final t = FakeTransport((_) async => reply(302, const [], headers: const [('Location', 'http://example.com/i.png')]));
      net.useTransport(t);
      await load('https://example.com/', 'https://example.com/i.png');
      expect(svc.iconFor('example.com'), isNull);
      expect(t.seen.length, 1, reason: 'the http address is never requested');
    });

    test('an endless redirect chain stops', () async {
      final t = FakeTransport((_) async => reply(302, const [], headers: const [('Location', '/again.png')]));
      net.useTransport(t);
      await load('https://example.com/', 'https://example.com/i.png');
      expect(svc.iconFor('example.com'), isNull);
      expect(t.seen.length, lessThanOrEqualTo(4));
    });

    test('only images are accepted', () async {
      for (final c in [
        (200, 'text/html', pngBytes),
        (200, 'image/svg+xml', pngBytes),
        (404, 'image/png', pngBytes),
        (200, 'image/png', utf8.encode('<!doctype html><html></html>')),
      ]) {
        svc.clear();
        net.useTransport(FakeTransport((_) async => reply(c.$1, c.$3, headers: [('Content-Type', c.$2)])));
        await load('https://example.com/', 'https://example.com/i.png');
        expect(svc.iconFor('example.com'), isNull, reason: '$c');
      }
      // Some servers send icons as octet-stream: fine when the bytes are an image.
      svc.clear();
      net.useTransport(FakeTransport((_) async => reply(200, pngBytes, headers: const [('Content-Type', 'application/octet-stream')])));
      await load('https://example.com/', 'https://example.com/i.png');
      expect(svc.iconFor('example.com'), isNotNull);
    });

    test('a too-large icon, a certificate problem or a blocked address gives no icon', () async {
      for (final code in [
        NativeErrorCode.tooLarge,
        NativeErrorCode.certificateInvalid,
        NativeErrorCode.blockedAddress,
        NativeErrorCode.timeout,
      ]) {
        svc.clear();
        final t = FakeTransport((_) async => throw failure(code));
        net.useTransport(t);
        // The icon is on a different host from the page, so even a blocked
        // address gets no second try over the system client.
        await load('https://example.com/', 'https://cdn.other.example/i.png');
        expect(svc.iconFor('example.com'), isNull, reason: '$code');
        expect(t.seen.length, 1, reason: '$code');
      }
    });
  });
}
