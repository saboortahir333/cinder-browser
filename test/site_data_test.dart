import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/security/site_data.dart';

import 'support/fake_cdp.dart';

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
    late FakeCdp cdp;

    setUp(() {
      cdp = FakeCdp()
        ..replies['Network.getCookies'] = {
          'cookies': [
            {'name': 'sid', 'domain': 'shop.example.com', 'path': '/'},
            {'name': 'pref', 'domain': '.example.com', 'path': '/cart'},
            {'name': 'bare', 'domain': 'shop.example.com'},
            {'domain': 'broken.example.com'},
          ],
        };
    });

    test('refuses a bad origin without touching the engine', () async {
      expect(await SiteData.clearForOrigin(transport: cdp, origin: 'about:blank'), isFalse);
      expect(await SiteData.clearForOrigin(transport: cdp, origin: ''), isFalse);
      expect(cdp.calls, isEmpty);
    });

    test('refuses a closed connection', () async {
      cdp.open = false;
      expect(await SiteData.clearForOrigin(transport: cdp, origin: 'https://a.com'), isFalse);
      expect(cdp.calls, isEmpty);
    });

    test('clears storage and every cookie of the site on the tab itself', () async {
      final ok = await SiteData.clearForOrigin(
        transport: cdp,
        origin: 'https://shop.example.com/cart?x=1',
      );
      expect(ok, isTrue);

      final clear = cdp.of('Storage.clearDataForOrigin').single;
      expect(clear.params, {'origin': 'https://shop.example.com', 'storageTypes': 'all'});
      expect(clear.session, isNull, reason: 'page-level call, no child session');

      final lookup = cdp.of('Network.getCookies').single;
      expect(lookup.params, {
        'urls': ['https://shop.example.com'],
      });

      expect(cdp.of('Network.deleteCookies').map((c) => c.params), [
        {'name': 'sid', 'domain': 'shop.example.com', 'path': '/'},
        {'name': 'pref', 'domain': '.example.com', 'path': '/cart'},
        {'name': 'bare', 'domain': 'shop.example.com', 'path': '/'},
      ]);
    });

    test('only sends what the native bridge allows', () async {
      await SiteData.clearForOrigin(transport: cdp, origin: 'https://shop.example.com');
      const allowed = {
        'Storage.clearDataForOrigin',
        'Network.getCookies',
        'Network.deleteCookies',
      };
      expect(cdp.calls.map((c) => c.method).toSet().difference(allowed), isEmpty);
    });

    test('leaves the connection open for its owner', () async {
      await SiteData.clearForOrigin(transport: cdp, origin: 'https://a.com');
      expect(cdp.isOpen, isTrue);
    });

    test('reports failure when the engine refuses to clear storage', () async {
      cdp.failures.add('Storage.clearDataForOrigin');
      expect(await SiteData.clearForOrigin(transport: cdp, origin: 'https://a.com'), isFalse);
      expect(cdp.of('Network.deleteCookies'), isEmpty);
    });

    test('reports failure when a cookie cannot be deleted, but tries the rest', () async {
      cdp.failures.add('Network.deleteCookies');
      expect(await SiteData.clearForOrigin(transport: cdp, origin: 'https://shop.example.com'), isFalse);
      expect(cdp.of('Network.deleteCookies'), hasLength(3));
    });

    test('reports failure when the cookie list cannot be read', () async {
      cdp.failures.add('Network.getCookies');
      expect(await SiteData.clearForOrigin(transport: cdp, origin: 'https://a.com'), isFalse);
    });

    test('a page that never answers times out as a failure', () async {
      cdp.hangs.add('Storage.clearDataForOrigin');
      final ok = await SiteData.clearForOrigin(
        transport: cdp,
        origin: 'https://a.com',
        timeout: const Duration(milliseconds: 50),
      );
      expect(ok, isFalse);
    });
  });
}
