import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/request_policy.dart';

void main() {
  RequestPolicy p() => RequestPolicy(
    matcher: (u, s, t) => u.contains('ads.example'),
    malwareHosts: {'evil.test', 'bad.example.net'},
  );

  RequestDecision doc(RequestPolicy policy, String url) =>
      policy.decide(url: url, documentUrl: '', resourceType: 'Document');

  test('upgrades http documents, not loopback or intranet', () {
    final policy = p();
    final d = doc(policy, 'http://example.org/a?b=1');
    expect(d, isA<UpgradeRequest>());
    expect((d as UpgradeRequest).httpsUrl, 'https://example.org/a?b=1');
    for (final u in [
      'http://localhost:3000/',
      'http://127.0.0.1/',
      'http://192.168.1.5/',
      'http://printer/',
      'http://nas.local/',
    ]) {
      expect(doc(policy, u), isA<AllowRequest>(), reason: u);
    }
  });

  test('explicit port is kept, user opt-out respected', () {
    final policy = p();
    final d = doc(policy, 'http://example.org:8080/');
    expect((d as UpgradeRequest).httpsUrl, 'https://example.org:8080/');
    policy.insecureOk.add('example.org');
    expect(doc(policy, 'http://example.org/'), isA<AllowRequest>());
  });

  test('trackers blocked as subresources, never as the page itself', () {
    final policy = p();
    RequestDecision script() => policy.decide(
      url: 'https://ads.example/x.js',
      documentUrl: 'https://news.org/',
      resourceType: 'Script',
    );
    expect(script(), isA<BlockRequest>());
    expect(doc(policy, 'https://ads.example/'), isA<AllowRequest>());
    policy.shieldsOff.add('news.org');
    expect(script(), isA<AllowRequest>());
  });

  group('frames inside a page', () {
    RequestDecision frame(RequestPolicy policy, String url, {String top = 'https://news.org/'}) =>
        policy.decide(url: url, documentUrl: top, resourceType: 'Document', subframe: true);

    test('an ad frame is blocked like any other sub-resource', () {
      final policy = p();
      expect(frame(policy, 'https://ads.example/frame.html'), isA<BlockRequest>());
      expect(frame(policy, 'https://news.org/embed'), isA<AllowRequest>());
      // The same address as the page the user asked for still loads.
      expect(doc(policy, 'https://ads.example/'), isA<AllowRequest>());
    });

    test('the matcher is told it is a frame, with the top-level page as source', () {
      final seen = <List<String>>[];
      final policy = RequestPolicy(matcher: (u, s, t) {
        seen.add([u, s, t]);
        return false;
      });
      frame(policy, 'https://cdn.example/f.html', top: 'https://news.org/a');
      expect(seen.single, ['https://cdn.example/f.html', 'https://news.org/a', RequestPolicy.subdocumentType]);
    });

    test('the page exception covers its frames; turning trackers off does too', () {
      final policy = p();
      policy.shieldsOff.add('news.org');
      expect(frame(policy, 'https://ads.example/frame.html'), isA<AllowRequest>());
      policy.shieldsOff.clear();
      policy.blockTrackers = false;
      expect(frame(policy, 'https://ads.example/frame.html'), isA<AllowRequest>());
    });

    test('http frames are upgraded and malware frames warned, whatever the page', () {
      final policy = p();
      expect(frame(policy, 'http://widgets.example.org/x'), isA<UpgradeRequest>());
      expect(frame(policy, 'https://evil.test/x'), isA<WarnRequest>());
      policy.shieldsOff.add('news.org');
      expect(frame(policy, 'https://evil.test/x'), isA<AllowRequest>());
    });
  });

  test('malware hosts and subdomains are warned', () {
    final policy = p();
    expect(doc(policy, 'https://evil.test/'), isA<WarnRequest>());
    expect(doc(policy, 'https://x.y.evil.test/'), isA<WarnRequest>());
    expect(doc(policy, 'https://notevil.test/'), isA<AllowRequest>());
  });

  test('internal and malformed requests pass untouched', () {
    final policy = p();
    expect(doc(policy, 'https://abc.extension.cinder.local/popup.html'), isA<AllowRequest>());
    expect(doc(policy, ':::'), isA<AllowRequest>());
    expect(doc(policy, 'data:text/plain,hi'), isA<AllowRequest>());
  });
}
