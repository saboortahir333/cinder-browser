import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/security/page_shield.dart';
import 'package:saboor_browser/security/request_policy.dart';

import 'support/fake_cdp.dart';

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue, reason: 'timed out waiting');
}

const _verdicts = {'Fetch.continueRequest', 'Fetch.failRequest', 'Fetch.fulfillRequest'};

/// What the shield did with [requestId]: 'continue', 'fail' or 'fulfill'.
Future<String> verdict(FakeCdp c, String requestId) async {
  Call? hit() {
    for (final call in c.calls) {
      if (_verdicts.contains(call.method) && call.params?['requestId'] == requestId) return call;
    }
    return null;
  }

  await until(() => hit() != null);
  return switch (hit()!.method) {
    'Fetch.continueRequest' => 'continue',
    'Fetch.failRequest' => 'fail',
    _ => 'fulfill',
  };
}

void pause(
  FakeCdp c,
  String requestId,
  String url,
  String type, {
  String? session,
  String frameId = 'P',
  Map<String, String> headers = const {},
}) => c.emit('Fetch.requestPaused', {
  'requestId': requestId,
  'resourceType': type,
  'frameId': frameId,
  'request': {'url': url, 'headers': headers},
}, session: session);

void attach(
  FakeCdp c, {
  required String session,
  String type = 'iframe',
  String target = 'F',
  String url = 'https://adhost.example/f',
  bool waiting = false,
  String? from,
}) => c.emit('Target.attachedToTarget', {
  'sessionId': session,
  'waitingForDebugger': waiting,
  'targetInfo': {'targetId': target, 'type': type, 'url': url},
}, session: from);

void main() {
  late FakeCdp cdp;
  late List<List<String>> seen;
  late List<String> blocked;
  late int lost;
  late RequestPolicy policy;
  late PageShield shield;

  setUp(() {
    cdp = FakeCdp()
      ..replies['Page.getFrameTree'] = {
        'frameTree': {
          'frame': {'id': 'P'},
        },
      };
    seen = [];
    blocked = [];
    lost = 0;
    policy = RequestPolicy(matcher: (u, s, t) {
      seen.add([u, s, t]);
      return u.contains('ads.example');
    });
    shield = PageShield(
      transport: cdp,
      policy: policy,
      onBlocked: blocked.add,
      onLost: () => lost++,
    );
  });

  tearDown(() => shield.stop());

  group('start', () {
    test('arms the page itself, then frames that live in other processes', () async {
      expect(await shield.start(url: 'https://news.org/'), isTrue);
      expect(shield.connected, isTrue);

      final order = cdp.calls.map((c) => c.method).toList();
      expect(order, ['Page.getFrameTree', 'Fetch.enable', 'Target.setAutoAttach']);
      final enable = cdp.of('Fetch.enable').single;
      expect(enable.session, isNull, reason: 'the page itself, not a child session');
      expect(enable.params, {
        'patterns': [
          {'urlPattern': '*', 'requestStage': 'Request'},
        ],
      });
      final auto = cdp.of('Target.setAutoAttach').single;
      expect(auto.session, isNull);
      expect(auto.params, {'autoAttach': true, 'waitForDebuggerOnStart': true, 'flatten': true});
    });

    test('fails, and stops intercepting, when the engine refuses Fetch.enable', () async {
      cdp.failures.add('Fetch.enable');
      expect(await shield.start(), isFalse);
      expect(shield.connected, isFalse);
      expect(cdp.of('Fetch.disable'), isNotEmpty);
    });

    test('fails, and stops intercepting, when frames cannot be auto-attached', () async {
      cdp.failures.add('Target.setAutoAttach');
      expect(await shield.start(), isFalse);
      expect(shield.connected, isFalse);
      expect(cdp.of('Fetch.disable'), isNotEmpty);
    });

    test('a closed connection cannot start', () async {
      cdp.open = false;
      expect(await shield.start(), isFalse);
      expect(cdp.calls, isEmpty);
    });

    test('without a frame tree an unknown frame counts as the page, never blocked', () async {
      cdp.failures.add('Page.getFrameTree');
      expect(await shield.start(url: 'https://news.org/'), isTrue);
      pause(cdp, 'r1', 'https://ads.example/', 'Document', frameId: 'whoever');
      expect(await verdict(cdp, 'r1'), 'continue');
    });
  });

  group('decisions', () {
    setUp(() async {
      expect(await shield.start(url: 'https://news.org/'), isTrue);
    });

    test('a sub-resource tracker is blocked, the page navigation never is', () async {
      pause(cdp, 'r1', 'https://ads.example/x.js', 'Script');
      expect(await verdict(cdp, 'r1'), 'fail');
      expect(cdp.of('Fetch.failRequest').single.params, {'requestId': 'r1', 'errorReason': 'BlockedByClient'});
      pause(cdp, 'r2', 'https://ads.example/', 'Document'); // the user's own navigation
      expect(await verdict(cdp, 'r2'), 'continue');
      expect(blocked, ['news.org']);
    });

    test('an iframe document in the page is blocked as a frame, against the top page', () async {
      pause(cdp, 'f1', 'https://ads.example/frame.html', 'Document', frameId: 'F1');
      expect(await verdict(cdp, 'f1'), 'fail');
      expect(seen.last, ['https://ads.example/frame.html', 'https://news.org/', RequestPolicy.subdocumentType]);
    });

    test('a frame navigating does not become "the page" for later requests', () async {
      pause(cdp, 'f1', 'https://widgets.test/embed', 'Document', frameId: 'F1');
      await verdict(cdp, 'f1');
      pause(cdp, 'r1', 'https://ads.example/t.js', 'Script');
      expect(await verdict(cdp, 'r1'), 'fail');
      expect(seen.last[1], 'https://news.org/');
    });

    test('the page navigating becomes the address later requests are judged against', () async {
      pause(cdp, 'n1', 'https://shop.org/cart', 'Document');
      expect(await verdict(cdp, 'n1'), 'continue');
      pause(cdp, 'r1', 'https://ads.example/y.js', 'Script');
      expect(await verdict(cdp, 'r1'), 'fail');
      expect(seen.last[1], 'https://shop.org/cart');
    });

    test('the owner reporting a new address covers commits that raise no document request', () async {
      shield.noteUrl('https://shop.org/back-in-history');
      pause(cdp, 'r1', 'https://ads.example/y.js', 'Script');
      expect(await verdict(cdp, 'r1'), 'fail');
      expect(seen.last[1], 'https://shop.org/back-in-history');
    });

    test('an HTTPS-only upgrade is answered with a redirect', () async {
      policy.httpsOnly = true;
      pause(cdp, 'u1', 'http://plain.example.org/page', 'Document');
      expect(await verdict(cdp, 'u1'), 'fulfill');
      final reply = cdp.of('Fetch.fulfillRequest').single.params!;
      expect(reply['responseCode'], 307);
      final headers = {for (final h in reply['responseHeaders'] as List) (h as Map)['name']: h['value']};
      expect(headers['Location'], 'https://plain.example.org/page');
    });

    test('a policy that throws lets the request through', () async {
      policy.matcher = (u, s, t) => throw StateError('engine down');
      pause(cdp, 'r1', 'https://ads.example/x.js', 'Script');
      expect(await verdict(cdp, 'r1'), 'continue');
    });

    test('without a known page address a sub-resource falls back to its Referer', () async {
      final bare = PageShield(transport: cdp, policy: policy);
      await bare.start(); // no address yet
      pause(cdp, 'r1', 'https://ads.example/x.js', 'Script', headers: {'Referer': 'https://ref.example/p'});
      await until(() => seen.isNotEmpty && seen.last[1] == 'https://ref.example/p');
      await bare.stop();
    });
  });

  group('frames in other processes', () {
    setUp(() async {
      expect(await shield.start(url: 'https://news.org/'), isTrue);
    });

    test('are armed on their own session, and nested frames after them', () async {
      attach(cdp, session: 'SF');
      await until(() => cdp.of('Fetch.enable').any((c) => c.session == 'SF'));
      await until(() => cdp.of('Target.setAutoAttach').any((c) => c.session == 'SF'));
    });

    test('are judged against the page that embeds them, not their own address', () async {
      attach(cdp, session: 'SF');
      await until(() => cdp.of('Fetch.enable').any((c) => c.session == 'SF'));
      pause(cdp, 'i1', 'https://ads.example/t.js', 'Script',
          session: 'SF', frameId: 'F', headers: {'Referer': 'https://adhost.example/f'});
      expect(await verdict(cdp, 'i1'), 'fail');
      expect(seen.last[1], 'https://news.org/');
      // The frame's own document, from its own session, is a frame document.
      pause(cdp, 'i2', 'https://ads.example/inner', 'Document', session: 'SF', frameId: 'F');
      expect(await verdict(cdp, 'i2'), 'fail');
      expect(seen.last[2], RequestPolicy.subdocumentType);
      // And the verdict goes back on that frame's session.
      expect(cdp.of('Fetch.failRequest').every((c) => c.session == 'SF'), isTrue);
    });

    test('a frame inside a frame is still judged against the top page', () async {
      attach(cdp, session: 'SF');
      await until(() => cdp.of('Fetch.enable').any((c) => c.session == 'SF'));
      attach(cdp, session: 'SG', target: 'G', from: 'SF');
      await until(() => cdp.of('Fetch.enable').any((c) => c.session == 'SG'));
      pause(cdp, 'g1', 'https://ads.example/t.js', 'Script', session: 'SG', frameId: 'G');
      expect(await verdict(cdp, 'g1'), 'fail');
      expect(seen.last[1], 'https://news.org/');
    });

    test('workers are resumed but not intercepted', () async {
      attach(cdp, session: 'SW', type: 'worker', target: 'W', waiting: true);
      await until(() => cdp.of('Runtime.runIfWaitingForDebugger').any((c) => c.session == 'SW'));
      expect(cdp.of('Fetch.enable').where((c) => c.session == 'SW'), isEmpty);
    });

    test('a frame that waits for the debugger is always resumed, even if arming fails', () async {
      cdp.failures.add('Fetch.enable');
      attach(cdp, session: 'SF', waiting: true);
      await until(() => cdp.of('Runtime.runIfWaitingForDebugger').any((c) => c.session == 'SF'));
    });

    test('the DevTools frontend is left alone', () async {
      attach(cdp, session: 'SD', type: 'page', target: 'D', url: 'devtools://devtools/bundled/x.html');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(cdp.of('Fetch.enable').where((c) => c.session == 'SD'), isEmpty);
    });
  });

  group('lifecycle', () {
    test('losing the connection is reported once and the shield reads as down', () async {
      await shield.start(url: 'https://news.org/');
      await cdp.close();
      await until(() => lost == 1);
      expect(shield.connected, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lost, 1);
    });

    test('a deliberate stop is not a loss, and releases the interception', () async {
      await shield.start(url: 'https://news.org/');
      attach(cdp, session: 'SF');
      await until(() => cdp.of('Fetch.enable').any((c) => c.session == 'SF'));

      await shield.stop();
      expect(shield.connected, isFalse);
      expect(cdp.of('Fetch.disable').map((c) => c.session), containsAll([null, 'SF']));
      final off = cdp.of('Target.setAutoAttach').last;
      expect(off.params!['autoAttach'], false);
      expect(cdp.isOpen, isTrue, reason: 'the tab keeps its connection for other uses');

      pause(cdp, 'late', 'https://ads.example/x.js', 'Script');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cdp.of('Fetch.failRequest'), isEmpty, reason: 'nothing is handled after stop');
      expect(lost, 0);
    });

    test('stopping twice, or after the connection is gone, does not throw', () async {
      await shield.start();
      await cdp.close();
      await shield.stop();
      await shield.stop();
    });
  });

  group('native bridge allow-list', () {
    late String header;
    setUpAll(() {
      header = File('third_party/webview_flutter_windows/windows/util/cdp_policy.h').readAsStringSync();
    });

    Set<String> listed(String name) {
      final start = header.indexOf('$name[] = {');
      final end = header.indexOf('};', start);
      return RegExp(r'"([A-Za-z.]+)"').allMatches(header.substring(start, end)).map((m) => m[1]!).toSet();
    }

    test('everything the shield sends and listens for is permitted natively', () async {
      await shield.start(url: 'https://news.org/');
      attach(cdp, session: 'SF', waiting: true);
      attach(cdp, session: 'SW', type: 'worker', target: 'W', waiting: true);
      await until(() => cdp.of('Runtime.runIfWaitingForDebugger').length == 2);
      pause(cdp, 'a', 'https://ads.example/x.js', 'Script');
      pause(cdp, 'b', 'https://fine.example/x.js', 'Script');
      policy.httpsOnly = true;
      pause(cdp, 'c', 'http://plain.example/', 'Document');
      pause(cdp, 'd', 'https://fine.example/', 'Document', frameId: 'F');
      await verdict(cdp, 'd');
      await shield.stop();

      final sent = cdp.calls.map((c) => c.method).toSet();
      expect(sent.difference(listed('kAllowedCdpMethods')), isEmpty);
      expect(kShieldEvents.toSet().difference(listed('kAllowedCdpEvents')), isEmpty);
      expect(jsonEncode(kShieldEvents), contains('Fetch.requestPaused'));
    });
  });
}
