import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/services/favicon_service.dart';

Uint8List png() => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0, 1, 2]);

void main() {
  final page = Uri.parse('https://www.example.com/a');

  group('parseIconUrl', () {
    test('accepts plain and JSON-quoted https URLs', () {
      expect(FaviconService.parseIconUrl('https://cdn.example.com/i.png', pageUri: page).toString(),
          'https://cdn.example.com/i.png');
      expect(FaviconService.parseIconUrl('"https://cdn.example.com/i.png"', pageUri: page).toString(),
          'https://cdn.example.com/i.png');
    });

    test('rejects non-http schemes, credentials, null and junk', () {
      for (final bad in [
        null,
        '',
        'null',
        'javascript:alert(1)',
        'data:image/png;base64,AAAA',
        'file:///C:/x.png',
        'https://user:pw@example.com/i.png',
        'not a url',
        '/relative.png',
      ]) {
        expect(FaviconService.parseIconUrl(bad, pageUri: page), isNull, reason: '$bad');
      }
    });

    test('a public page cannot point the browser at the local network', () {
      for (final h in ['http://localhost/i.png', 'http://127.0.0.1/i.png', 'http://192.168.1.1/i.png', 'http://10.0.0.5/i.png']) {
        expect(FaviconService.parseIconUrl(h, pageUri: page), isNull, reason: h);
      }
    });

    test('a local page may use its own local icon', () {
      expect(FaviconService.parseIconUrl('http://localhost:3000/i.png', pageUri: Uri.parse('http://localhost:3000/')),
          isNotNull);
    });

    test('a secure page never gets its icon over plain HTTP', () {
      expect(FaviconService.parseIconUrl('http://cdn.example.com/i.png?v=2', pageUri: page).toString(),
          'https://cdn.example.com/i.png?v=2');
      expect(FaviconService.parseIconUrl('http://cdn.example.com:80/i.png', pageUri: page).toString(),
          'https://cdn.example.com/i.png');
      expect(FaviconService.parseIconUrl('http://cdn.example.com:8080/i.png', pageUri: page).toString(),
          'https://cdn.example.com:8080/i.png');
      // An http page may use http.
      expect(
        FaviconService.parseIconUrl('http://cdn.example.com/i.png', pageUri: Uri.parse('http://old.example.com/')).toString(),
        'http://cdn.example.com/i.png',
      );
    });

    test('rejects absurdly long URLs', () {
      expect(FaviconService.parseIconUrl('https://a.com/${'x' * 3000}', pageUri: page), isNull);
    });
  });

  group('looksLikeImage', () {
    test('recognises the formats Flutter can decode', () {
      expect(FaviconService.looksLikeImage(png()), isTrue);
      expect(FaviconService.looksLikeImage(Uint8List.fromList([0, 0, 1, 0, 1, 0, 16, 16, 0, 0, 1, 0, 32])), isTrue);
      expect(FaviconService.looksLikeImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0])), isTrue);
      expect(FaviconService.looksLikeImage(Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0, 0, 0, 0, 0, 0])), isTrue);
      expect(
        FaviconService.looksLikeImage(Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
        isTrue,
      );
    });

    test('rejects HTML, SVG, empty and tiny payloads', () {
      expect(FaviconService.looksLikeImage(Uint8List.fromList('<!doctype html><html>'.codeUnits)), isFalse);
      expect(FaviconService.looksLikeImage(Uint8List.fromList('<svg xmlns="http://www.w3.org/2000/svg"/>'.codeUnits)), isFalse);
      expect(FaviconService.looksLikeImage(Uint8List(0)), isFalse);
      expect(FaviconService.looksLikeImage(Uint8List.fromList([0x89, 0x50])), isFalse);
    });
  });

  group('refresh', () {
    late FaviconService svc;
    setUp(() {
      svc = FaviconService.instance..clear();
    });
    tearDown(() {
      svc.fetchOverride = null;
      svc.clear();
    });

    test('fetches the declared icon, stores it by normalised host and notifies', () async {
      final fetched = <Uri>[];
      svc.fetchOverride = (uri, {required allowLocal}) async {
        fetched.add(uri);
        return png();
      };
      var notified = 0;
      svc.addListener(() => notified++);
      await svc.refresh(
        pageUrl: 'https://www.example.com/page',
        runScript: (_) async => '"https://static.example.com/fav.png"',
      );
      expect(fetched.single.toString(), 'https://static.example.com/fav.png');
      expect(svc.iconFor('example.com'), isNotNull);
      expect(svc.iconFor('WWW.Example.com'), isNotNull); // same key
      expect(notified, 1);
    });

    test('falls back to /favicon.ico when the page declares nothing usable', () async {
      final fetched = <Uri>[];
      svc.fetchOverride = (uri, {required allowLocal}) async {
        fetched.add(uri);
        return png();
      };
      await svc.refresh(pageUrl: 'https://news.example.org/x', runScript: (_) async => 'null');
      expect(fetched.single.toString(), 'https://news.example.org/favicon.ico');
    });

    test('falls back when the script throws', () async {
      svc.fetchOverride = (uri, {required allowLocal}) async => png();
      await svc.refresh(pageUrl: 'https://a.example.net/', runScript: (_) async => throw StateError('no page'));
      expect(svc.iconFor('a.example.net'), isNotNull);
    });

    test('does not fetch again once cached', () async {
      var n = 0;
      svc.fetchOverride = (uri, {required allowLocal}) async {
        n++;
        return png();
      };
      for (var i = 0; i < 3; i++) {
        await svc.refresh(pageUrl: 'https://cached.example.com/', runScript: (_) async => null);
      }
      expect(n, 1);
    });

    test('gives up after two misses', () async {
      var n = 0;
      svc.fetchOverride = (uri, {required allowLocal}) async {
        n++;
        return null;
      };
      for (var i = 0; i < 5; i++) {
        await svc.refresh(pageUrl: 'https://nofav.example.com/', runScript: (_) async => null);
      }
      expect(n, 2);
      expect(svc.iconFor('nofav.example.com'), isNull);
    });

    test('ignores non-web pages', () async {
      var n = 0;
      svc.fetchOverride = (uri, {required allowLocal}) async {
        n++;
        return png();
      };
      for (final u in ['', 'about:blank', 'file:///C:/a.html', 'cinder://x']) {
        await svc.refresh(pageUrl: u, runScript: (_) async => null);
      }
      expect(n, 0);
    });

    test('does not allow local fetches for a public page', () async {
      bool? allow;
      svc.fetchOverride = (uri, {required allowLocal}) async {
        allow = allowLocal;
        return png();
      };
      await svc.refresh(pageUrl: 'https://public.example.com/', runScript: (_) async => null);
      expect(allow, isFalse);
    });

    test('pick script returns a string expression', () {
      expect(FaviconService.pickIconScript, contains('favicon.ico'));
      expect(FaviconService.pickIconScript.trim().endsWith('})()'), isTrue);
    });
  });
}
