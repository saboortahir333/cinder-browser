import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/security/site_data.dart';

void main() {
  group('SiteData.normalizeOrigin', () {
    test('keeps scheme and host, drops path and default port', () {
      expect(SiteData.normalizeOrigin('https://Example.com/a/b?c=d'), 'https://example.com');
      expect(SiteData.normalizeOrigin('https://example.com:443/x'), 'https://example.com');
      expect(SiteData.normalizeOrigin('http://example.com:80/'), 'http://example.com');
    });

    test('keeps a non-default port', () {
      expect(SiteData.normalizeOrigin('http://localhost:3000/app'), 'http://localhost:3000');
    });

    test('rejects everything that is not an http(s) page', () {
      expect(SiteData.normalizeOrigin(''), isNull);
      expect(SiteData.normalizeOrigin('about:blank'), isNull);
      expect(SiteData.normalizeOrigin('file:///C:/x.html'), isNull);
      expect(SiteData.normalizeOrigin('javascript:alert(1)'), isNull);
      expect(SiteData.normalizeOrigin('cinder://settings'), isNull);
    });
  });

  group('SiteData.clearForOrigin', () {
    test('refuses without a DevTools port or with a bad origin', () async {
      expect(await SiteData.clearForOrigin(port: 0, origin: 'https://a.com'), isFalse);
      expect(await SiteData.clearForOrigin(port: 9, origin: 'about:blank'), isFalse);
    });

    test('returns false when nothing listens', () async {
      final probe = await ServerSocket.bind('127.0.0.1', 0);
      final port = probe.port;
      await probe.close();
      expect(await SiteData.clearForOrigin(port: port, origin: 'https://a.com'), isFalse);
    });

    test('clears storage and cookies of the site through the page session', () async {
      final calls = <Map<String, dynamic>>[];
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      final port = server.port;
      unawaited(() async {
        await for (final req in server) {
          if (req.uri.path == '/json/version') {
            req.response
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'webSocketDebuggerUrl': 'ws://127.0.0.1:$port/devtools/browser/x'}));
            await req.response.close();
            continue;
          }
          final ws = await WebSocketTransformer.upgrade(req);
          ws.listen((data) {
            final m = jsonDecode(data as String) as Map<String, dynamic>;
            calls.add(m);
            Map<String, dynamic> result = {};
            switch (m['method']) {
              case 'Target.getTargets':
                result = {
                  'targetInfos': [
                    {'type': 'page', 'targetId': 'other', 'url': 'https://other.com/'},
                    {'type': 'page', 'targetId': 'mine', 'url': 'https://shop.example.com/cart'},
                    {'type': 'page', 'targetId': 'dev', 'url': 'devtools://devtools/x'},
                  ],
                };
              case 'Target.attachToTarget':
                result = {'sessionId': 'S1'};
              case 'Network.getCookies':
                result = {
                  'cookies': [
                    {'name': 'sid', 'domain': 'shop.example.com', 'path': '/'},
                    {'name': 'pref', 'domain': '.example.com', 'path': '/'},
                  ],
                };
            }
            ws.add(jsonEncode({'id': m['id'], 'result': result}));
          });
        }
      }());

      final ok = await SiteData.clearForOrigin(port: port, origin: 'https://shop.example.com/cart?x=1');
      expect(ok, isTrue);

      final attach = calls.firstWhere((c) => c['method'] == 'Target.attachToTarget');
      expect((attach['params'] as Map)['targetId'], 'mine'); // the site's own tab
      final clear = calls.firstWhere((c) => c['method'] == 'Storage.clearDataForOrigin');
      expect(clear['sessionId'], 'S1');
      expect((clear['params'] as Map)['origin'], 'https://shop.example.com');
      expect((clear['params'] as Map)['storageTypes'], 'all');
      final deleted = calls.where((c) => c['method'] == 'Network.deleteCookies').toList();
      expect(deleted.map((c) => (c['params'] as Map)['name']), ['sid', 'pref']);
      expect(calls.last['method'], 'Target.detachFromTarget');
    });

    test('reports failure when the engine returns an error', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      final port = server.port;
      unawaited(() async {
        await for (final req in server) {
          if (req.uri.path == '/json/version') {
            req.response
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'webSocketDebuggerUrl': 'ws://127.0.0.1:$port/b'}));
            await req.response.close();
            continue;
          }
          final ws = await WebSocketTransformer.upgrade(req);
          ws.listen((data) {
            final m = jsonDecode(data as String) as Map<String, dynamic>;
            switch (m['method']) {
              case 'Target.getTargets':
                ws.add(jsonEncode({
                  'id': m['id'],
                  'result': {
                    'targetInfos': [
                      {'type': 'page', 'targetId': 't', 'url': 'https://a.com/'},
                    ],
                  },
                }));
              case 'Target.attachToTarget':
                ws.add(jsonEncode({'id': m['id'], 'result': {'sessionId': 'S'}}));
              default:
                ws.add(jsonEncode({'id': m['id'], 'error': {'code': -32000, 'message': 'nope'}}));
            }
          });
        }
      }());
      expect(await SiteData.clearForOrigin(port: port, origin: 'https://a.com'), isFalse);
    });
  });
}
