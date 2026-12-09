import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/security/browsing_data.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/services/app_services.dart';
import 'package:saboor_browser/services/cloud_store.dart';
import 'package:saboor_browser/services/history_service.dart';

import 'support/fake_cdp.dart';

class _GuestKeys implements VaultKeySource {
  @override
  String? userId;
  @override
  Uint8List? masterKey;
  @override
  Future<void> invalidateKey() async {}
}

class _Api implements RecordApi {
  @override
  dynamic noSuchMethod(Invocation i) async => <RecordRow>[];
}

ConnectionView view(ConnectionKind kind) => ConnectionView(kind: kind, label: '', summary: '');

void main() {
  group('"Not secure" label next to the lock', () {
    test('plain http shows it, a secure page and Cinder pages do not', () {
      expect(connectionBadgeText(view(ConnectionKind.insecureHttp), 'http://example.com/'), 'Not secure');
      expect(connectionBadgeText(view(ConnectionKind.certificateError), 'https://bad.example/'), 'Not secure');
      expect(connectionBadgeText(view(ConnectionKind.notFullySecure), 'https://mixed.example/'), 'Not fully secure');
      for (final k in [
        ConnectionKind.secure,
        ConnectionKind.checking,
        ConnectionKind.unverified,
        ConnectionKind.internal,
        ConnectionKind.none,
      ]) {
        expect(connectionBadgeText(view(k), 'https://example.com/'), isNull, reason: '$k');
      }
    });

    test('a page on this machine is not labelled, a LAN page is', () {
      final v = view(ConnectionKind.insecureHttp);
      for (final u in [
        'http://localhost:3000/',
        'http://app.localhost/',
        'http://127.0.0.1:8080/x',
        'http://[::1]/',
      ]) {
        expect(connectionBadgeText(v, u), isNull, reason: u);
      }
      for (final u in ['http://192.168.1.5/', 'http://10.0.0.2/', 'http://intranet/', 'http://example.com/']) {
        expect(connectionBadgeText(v, u), 'Not secure', reason: u);
      }
    });

    test('it follows what connectionView decides for a real address', () {
      final http = connectionView(url: 'http://example.com/', state: null, loading: false);
      expect(connectionBadgeText(http, 'http://example.com/'), 'Not secure');
      final cinder = connectionView(url: 'cinder://newtab', state: null, loading: false);
      expect(connectionBadgeText(cinder, 'cinder://newtab'), isNull);
    });
  });

  group('time range', () {
    final now = DateTime.utc(2026, 5, 20, 12);
    test('cutoffs', () {
      expect(ClearRange.lastHour.cutoff(now), DateTime.utc(2026, 5, 20, 11));
      expect(ClearRange.lastDay.cutoff(now), DateTime.utc(2026, 5, 19, 12));
      expect(ClearRange.lastWeek.cutoff(now), DateTime.utc(2026, 5, 13, 12));
      expect(ClearRange.allTime.cutoff(now), isNull);
    });

    test('every range has a label', () {
      expect(ClearRange.values.map((r) => r.label), ['Last hour', 'Last 24 hours', 'Last 7 days', 'All time']);
    });
  });

  group('engine clearing', () {
    test('cookies and cache are separate calls with no parameters', () async {
      final cdp = FakeCdp();
      final r = await BrowsingData.clearEngine(transport: cdp, cookies: true, cache: true);
      expect(r.cookies, isTrue);
      expect(r.cache, isTrue);
      expect(cdp.calls.map((c) => c.method), ['Network.clearBrowserCookies', 'Network.clearBrowserCache']);
      expect(cdp.calls.every((c) => (c.params ?? {}).isEmpty), isTrue);
    });

    test('only what was asked for is cleared', () async {
      final cdp = FakeCdp();
      final r = await BrowsingData.clearEngine(transport: cdp, cookies: false, cache: true);
      expect(r.cookies, isNull);
      expect(r.cache, isTrue);
      expect(cdp.calls.map((c) => c.method), ['Network.clearBrowserCache']);
    });

    test('one part failing does not skip the other', () async {
      final cdp = FakeCdp()..failures.add('Network.clearBrowserCookies');
      final r = await BrowsingData.clearEngine(transport: cdp, cookies: true, cache: true);
      expect(r.cookies, isFalse);
      expect(r.cache, isTrue);
    });

    test('a hung or closed engine is a failure, not a hang', () async {
      final hung = FakeCdp()..hangs.add('Network.clearBrowserCache');
      final r = await BrowsingData.clearEngine(
        transport: hung,
        cookies: false,
        cache: true,
        timeout: const Duration(milliseconds: 50),
      );
      expect(r.cache, isFalse);
      final closed = FakeCdp()..open = false;
      final c = await BrowsingData.clearEngine(transport: closed, cookies: true, cache: true);
      expect((c.cookies, c.cache), (false, false));
      expect(closed.calls, isEmpty);
    });
  });

  group('BrowsingData.run', () {
    final now = DateTime.utc(2026, 5, 20, 12);
    Future<CdpTransport?> noEngine() async => null;

    test('history only: passes the cutoff and never opens the engine', () async {
      DateTime? seen = DateTime(1);
      var engineAsked = false;
      final r = await BrowsingData.run(
        selection: const BrowsingDataSelection(),
        range: ClearRange.lastDay,
        now: now,
        clearHistory: (since) async {
          seen = since;
          return 7;
        },
        engine: () async {
          engineAsked = true;
          return null;
        },
      );
      expect(seen, DateTime.utc(2026, 5, 19, 12));
      expect(engineAsked, isFalse);
      expect(r.historyRemoved, 7);
      expect(r.cookies, isNull);
      expect(r.ok, isTrue);
      expect(r.summary(), 'Cleared history.');
    });

    test('all three, all time', () async {
      final cdp = FakeCdp();
      DateTime? seen = DateTime(1);
      final r = await BrowsingData.run(
        selection: const BrowsingDataSelection(cookies: true, cache: true),
        range: ClearRange.allTime,
        now: now,
        clearHistory: (since) async {
          seen = since;
          return 3;
        },
        engine: () async => cdp,
      );
      expect(seen, isNull);
      expect(r.summary(), 'Cleared history, cookies, cached files.');
      expect(cdp.calls.length, 2);
    });

    test('a history failure is reported and does not stop cookies', () async {
      final cdp = FakeCdp();
      final r = await BrowsingData.run(
        selection: const BrowsingDataSelection(cookies: true),
        range: ClearRange.allTime,
        now: now,
        clearHistory: (_) async => throw StateError('db'),
        engine: () async => cdp,
      );
      expect(r.ok, isFalse);
      expect(r.historyRemoved, -1);
      expect(r.cookies, isTrue);
      expect(r.summary(), 'Could not clear history.');
    });

    test('no engine connection means cookies and cache are reported as failed', () async {
      final r = await BrowsingData.run(
        selection: const BrowsingDataSelection(history: false, cookies: true, cache: true),
        range: ClearRange.allTime,
        now: now,
        clearHistory: (_) async => 0,
        engine: noEngine,
      );
      expect(r.ok, isFalse);
      expect(r.summary(), 'Could not clear cookies, cached files.');
    });

    test('an engine lookup that throws is a failure too', () async {
      final r = await BrowsingData.run(
        selection: const BrowsingDataSelection(history: false, cache: true),
        range: ClearRange.allTime,
        now: now,
        clearHistory: (_) async => 0,
        engine: () async => throw StateError('no tab'),
      );
      expect(r.cache, isFalse);
    });

    test('an empty selection is recognised', () {
      const none = BrowsingDataSelection(history: false);
      expect(none.isEmpty, isTrue);
      expect(none.copyWith(cache: true).isEmpty, isFalse);
      expect(const BrowsingDataResult().summary(), 'Nothing selected.');
    });
  });

  group('HistoryService.clearSince', () {
    late CloudStore cloud;
    setUp(() {
      cloud = CloudStore(api: _Api(), keys: _GuestKeys(), profileId: 'default', autoFlush: false);
      AppServices.overrideCloud(cloud);
    });

    void visit(String url, DateTime at) => cloud.put('history', cloud.idFor('history', url), {
          'url': url,
          'title': url,
          'last_visited_at': at.toUtc().toIso8601String(),
          'visit_count': 1,
        });
    void search(String q, DateTime at) => cloud.put('search', cloud.idFor('search', q.toLowerCase()), {
          'query_text': q,
          'searched_at': at.toUtc().toIso8601String(),
        });

    test('removes only what falls inside the range', () async {
      final now = DateTime.now();
      visit('https://new.example/', now.subtract(const Duration(minutes: 5)));
      visit('https://today.example/', now.subtract(const Duration(hours: 5)));
      visit('https://old.example/', now.subtract(const Duration(days: 30)));
      search('Fresh Query', now.subtract(const Duration(minutes: 1)));
      search('old query', now.subtract(const Duration(days: 40)));

      final removed = await HistoryService.instance.clearSince(now.subtract(const Duration(hours: 1)));
      expect(removed, 2);
      expect(cloud.values('history').map((r) => r['url']), ['https://today.example/', 'https://old.example/']);
      expect(cloud.values('search').map((r) => r['query_text']), ['old query']);
    });

    test('a week keeps older entries and drops newer ones', () async {
      final now = DateTime.now();
      visit('https://a.example/', now.subtract(const Duration(days: 2)));
      visit('https://b.example/', now.subtract(const Duration(days: 10)));
      final removed = await HistoryService.instance.clearSince(now.subtract(const Duration(days: 7)));
      expect(removed, 1);
      expect(cloud.values('history').single['url'], 'https://b.example/');
    });

    test('null clears everything and says how many', () async {
      final now = DateTime.now();
      visit('https://a.example/', now);
      visit('https://b.example/', now.subtract(const Duration(days: 400)));
      search('q', now);
      expect(await HistoryService.instance.clearSince(null), 3);
      expect(cloud.values('history'), isEmpty);
      expect(cloud.values('search'), isEmpty);
    });

    test('records with an unreadable date are left alone', () async {
      cloud.put('history', cloud.idFor('history', 'https://odd.example/'), {
        'url': 'https://odd.example/',
        'last_visited_at': 'not a date',
      });
      expect(await HistoryService.instance.clearSince(DateTime.now().subtract(const Duration(days: 1))), 0);
      expect(cloud.values('history'), hasLength(1));
    });
  });

  group('native allow-list', () {
    late Set<String> allowed;
    setUpAll(() {
      final header = File('third_party/webview_flutter_windows/windows/util/cdp_policy.h').readAsStringSync();
      final block = RegExp(r'kAllowedCdpMethods\[\] = \{([\s\S]*?)\};').firstMatch(header)!.group(1)!;
      allowed = RegExp(r'"([^"]+)"').allMatches(block).map((m) => m.group(1)!).toSet();
    });

    test('carries exactly the two new calls, and nothing that runs page script', () {
      expect(allowed, containsAll(['Network.clearBrowserCookies', 'Network.clearBrowserCache']));
      expect(allowed, isNot(contains('Runtime.evaluate')));
      expect(allowed, isNot(contains('Network.setCookie')));
      expect(allowed, isNot(contains('Storage.getCookies')));
    });

    test('everything the clearing code sends is on the list', () async {
      final cdp = FakeCdp();
      await BrowsingData.clearEngine(transport: cdp, cookies: true, cache: true);
      expect(cdp.calls.map((c) => c.method).toSet().difference(allowed), isEmpty);
    });
  });
}
