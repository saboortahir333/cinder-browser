import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/request_filter.dart';
import 'package:saboor_browser/security/request_policy.dart';

import 'support/fake_cdp.dart';

FakeCdp _engine() => FakeCdp()
  ..replies['Page.getFrameTree'] = {
    'frameTree': {
      'frame': {'id': 'P'},
    },
  };

void _pause(FakeCdp c, String id, String url, {String type = 'Script'}) => c.emit('Fetch.requestPaused', {
  'requestId': id,
  'resourceType': type,
  'frameId': 'P',
  'request': {'url': url, 'headers': <String, String>{}},
});

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue, reason: 'timed out waiting');
}

void main() {
  late RequestFilter filter;
  late List<Object> lost;
  late List<List<String>> seen;

  setUp(() {
    lost = [];
    seen = [];
    final policy = RequestPolicy(matcher: (u, s, t) {
      seen.add([u, s, t]);
      return u.contains('ads.example');
    });
    filter = RequestFilter(policy: policy, onLost: lost.add);
  });

  tearDown(() => filter.dispose());

  test('attaching a webview arms it and reports it live', () async {
    final a = _engine();
    expect(filter.isLive('tab-a'), isFalse);
    expect(await filter.attach('tab-a', a, url: 'https://news.org/'), isTrue);
    expect(filter.isLive('tab-a'), isTrue);
    expect(a.of('Fetch.enable'), hasLength(1));
  });

  test('a webview that cannot be armed is reported not live', () async {
    final a = _engine()..failures.add('Fetch.enable');
    expect(await filter.attach('tab-a', a), isFalse);
    expect(filter.isLive('tab-a'), isFalse);
  });

  test('each webview is judged against its own page, and blocks add up across them', () async {
    final a = _engine();
    final b = _engine();
    await filter.attach('a', a, url: 'https://news.org/');
    await filter.attach('b', b, url: 'https://shop.org/');

    _pause(a, 'r1', 'https://ads.example/1.js');
    _pause(a, 'r2', 'https://ads.example/2.js');
    _pause(b, 'r3', 'https://ads.example/3.js');
    await _until(() => a.of('Fetch.failRequest').length == 2 && b.of('Fetch.failRequest').length == 1);

    expect(filter.blockedByHost, {'news.org': 2, 'shop.org': 1});
    expect(filter.blockedTotal.value, 3);
    expect(seen.map((s) => s[1]).toSet(), {'https://news.org/', 'https://shop.org/'});
  });

  test('a new address reported for one webview reaches only that one', () async {
    final a = _engine();
    final b = _engine();
    await filter.attach('a', a, url: 'https://news.org/');
    await filter.attach('b', b, url: 'https://shop.org/');
    filter.pageUrlChanged('a', 'https://blog.org/post');
    filter.pageUrlChanged('unknown', 'https://nowhere.org/'); // harmless

    _pause(a, 'r1', 'https://ads.example/1.js');
    _pause(b, 'r2', 'https://ads.example/2.js');
    await _until(() => seen.length == 2);
    expect(seen.firstWhere((s) => s[0].endsWith('1.js'))[1], 'https://blog.org/post');
    expect(seen.firstWhere((s) => s[0].endsWith('2.js'))[1], 'https://shop.org/');
  });

  test('attaching again for the same tab replaces the old shield', () async {
    final first = _engine();
    final second = _engine();
    await filter.attach('a', first, url: 'https://news.org/');
    await filter.attach('a', second, url: 'https://news.org/');
    expect(first.of('Fetch.disable'), isNotEmpty);
    expect(filter.isLive('a'), isTrue);
    expect(lost, isEmpty, reason: 'replacing is not losing');

    _pause(first, 'old', 'https://ads.example/x.js');
    _pause(second, 'new', 'https://ads.example/x.js');
    await _until(() => second.of('Fetch.failRequest').length == 1);
    expect(first.of('Fetch.failRequest'), isEmpty);
  });

  test('detaching stops filtering that webview without reporting a loss', () async {
    final a = _engine();
    await filter.attach('a', a, url: 'https://news.org/');
    await filter.detach('a');
    expect(filter.isLive('a'), isFalse);
    expect(a.of('Fetch.disable'), isNotEmpty);
    expect(a.isOpen, isTrue);
    expect(lost, isEmpty);
    await filter.detach('a'); // twice is fine
  });

  test('losing a webview connection is reported once, with the tab it belongs to', () async {
    final a = _engine();
    final b = _engine();
    await filter.attach('a', a, url: 'https://news.org/');
    await filter.attach('b', b, url: 'https://shop.org/');
    await a.close();
    await _until(() => lost.isNotEmpty);
    expect(lost, ['a']);
    expect(filter.isLive('a'), isFalse);
    expect(filter.isLive('b'), isTrue);
  });

  test('dispose releases every webview and later attaches do nothing', () async {
    final a = _engine();
    final b = _engine();
    await filter.attach('a', a);
    await filter.attach('b', b);
    await filter.dispose();
    expect(a.of('Fetch.disable'), isNotEmpty);
    expect(b.of('Fetch.disable'), isNotEmpty);
    expect(lost, isEmpty);
    expect(await filter.attach('c', _engine()), isFalse);
    expect(filter.isLive('a'), isFalse);
  });

  test('the deceptive-site page escapes the host and carries no script', () {
    final html = RequestFilter.warningPage('malware', '<b>x</b>', 'https://x');
    expect(html, isNot(contains('<b>x</b>')));
    expect(html.toLowerCase(), isNot(contains('<script')));
  });
}
