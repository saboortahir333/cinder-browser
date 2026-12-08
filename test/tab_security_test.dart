import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/security/tab_security.dart';

import 'support/fake_cdp.dart';

const _event = 'Security.visibleSecurityStateChanged';

Map<String, dynamic> _report(String state, {List<String> issues = const []}) => {
  'visibleSecurityState': {'securityState': state, 'securityStateIssueIds': issues},
};

/// Lets queued microtasks and the fake's async replies run.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeCdp cdp;
  late TabSecurity sec;
  late int notified;

  setUp(() {
    cdp = FakeCdp();
    sec = TabSecurity();
    notified = 0;
    sec.addListener(() => notified++);
  });
  tearDown(() => sec.dispose());

  List<String> methods() => cdp.calls.map((c) => c.method).toList();

  test('attaching turns the engine report on', () async {
    await sec.attach(cdp);
    expect(methods(), ['Security.enable']);
    expect(sec.isAttached, isTrue);
    expect(sec.state, isNull); // nothing is claimed before the engine reports
  });

  test('the engine report for the page itself becomes the state', () async {
    await sec.attach(cdp);
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state?.level, SecurityLevel.secure);
    expect(notified, 1);
  });

  test('reports from child sessions (frames, workers) are ignored', () async {
    await sec.attach(cdp);
    cdp.emit(_event, _report('secure'), session: 'CHILD');
    await _settle();
    expect(sec.state, isNull);
  });

  test('other events and garbage payloads are ignored', () async {
    await sec.attach(cdp);
    cdp.emit('Fetch.requestPaused', _report('secure'));
    cdp.emit(_event, {'visibleSecurityState': 'nope'});
    cdp.emit(_event, {});
    await _settle();
    expect(sec.state, isNull);
    expect(notified, 0);
  });

  test('a failing enable leaves the state empty and does not throw', () async {
    cdp.failures.add('Security.enable');
    await sec.attach(cdp);
    expect(sec.state, isNull);
  });

  test('moving to another origin drops the old report at once and asks the engine again', () async {
    await sec.attach(cdp);
    sec.pageUrlChanged('https://a.test/');
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state, isNotNull);
    cdp.calls.clear();

    sec.pageUrlChanged('https://b.test/');
    expect(sec.state, isNull, reason: 'never shown against the new page');
    await _settle();
    await _settle();
    expect(methods(), ['Security.disable', 'Security.enable']);

    // The engine answers the new enable with the new page's state.
    cdp.emit(_event, _report('neutral', issues: ['displayed-mixed-content']));
    await _settle();
    expect(sec.state?.level, SecurityLevel.neutral);
  });

  test('a report that arrives before the address does is not lost: the re-ask restores it', () async {
    await sec.attach(cdp);
    // The engine reported the new page first; the tab's address follows.
    cdp.emit(_event, _report('secure'));
    await _settle();
    cdp.calls.clear();
    sec.pageUrlChanged('https://new.test/');
    expect(sec.state, isNull);
    await _settle();
    await _settle();
    expect(methods(), ['Security.disable', 'Security.enable']);
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state?.level, SecurityLevel.secure);
  });

  test('a new path on the same origin keeps the report', () async {
    await sec.attach(cdp);
    sec.pageUrlChanged('https://a.test/one');
    cdp.emit(_event, _report('secure'));
    await _settle();
    cdp.calls.clear();
    sec.pageUrlChanged('https://a.test/two?x=1');
    expect(sec.state, isNotNull);
    await _settle();
    expect(cdp.calls, isEmpty);
  });

  test('http and https on the same host are different origins', () async {
    await sec.attach(cdp);
    sec.pageUrlChanged('https://a.test/');
    cdp.emit(_event, _report('secure'));
    await _settle();
    sec.pageUrlChanged('http://a.test/');
    expect(sec.state, isNull);
  });

  test('overlapping re-asks share one disable/enable pair', () async {
    await sec.attach(cdp);
    cdp.calls.clear();
    final a = sec.resync();
    final b = sec.resync();
    await Future.wait([a, b]);
    expect(methods(), ['Security.disable', 'Security.enable']);
    await sec.resync(); // a later one starts a new pair
    expect(methods(), ['Security.disable', 'Security.enable', 'Security.disable', 'Security.enable']);
  });

  test('a finished page with no report is re-asked once more; one with a report is not', () async {
    await sec.attach(cdp);
    cdp.calls.clear();
    sec.pageFinishedLoading();
    await _settle();
    await _settle();
    expect(methods(), ['Security.disable', 'Security.enable']);

    cdp.emit(_event, _report('secure'));
    await _settle();
    cdp.calls.clear();
    sec.pageFinishedLoading();
    await _settle();
    expect(cdp.calls, isEmpty);
  });

  test('when the connection closes the state is forgotten', () async {
    await sec.attach(cdp);
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state, isNotNull);
    await cdp.close();
    await _settle();
    expect(sec.state, isNull);
    expect(sec.isAttached, isFalse);
  });

  test('detach (the tab went to sleep) forgets the report and ignores the old connection', () async {
    await sec.attach(cdp);
    cdp.emit(_event, _report('secure'));
    await _settle();
    sec.detach();
    expect(sec.state, isNull);
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state, isNull);
  });

  test('attaching to a new connection replaces the old one', () async {
    await sec.attach(cdp);
    final other = FakeCdp();
    await sec.attach(other);
    cdp.emit(_event, _report('secure'));
    other.emit(_event, _report('insecure'));
    await _settle();
    expect(sec.state?.level, SecurityLevel.insecure);
  });

  test('origin keys', () {
    expect(TabSecurity.originOf('https://A.test/x'), 'https://a.test:');
    expect(TabSecurity.originOf('https://a.test:8443/'), 'https://a.test:8443');
    expect(TabSecurity.originOf('cinder://newtab'), 'cinder://newtab:');
    expect(TabSecurity.originOf('about:blank'), '');
    expect(TabSecurity.originOf(''), '');
  });

  test('an event after dispose does not notify or throw', () async {
    final s = TabSecurity();
    await s.attach(cdp);
    s.dispose();
    cdp.emit(_event, _report('secure'));
    await _settle();
    // (tearDown disposes `sec`, a different object.)
  });

  test('the transport events list names what the tracker reads', () {
    expect(kSecurityEvents, contains(_event));
  });

  test('every call and event the tracker uses is allowed by the native bridge, and nothing broader', () async {
    await sec.attach(cdp);
    await sec.resync();
    final sent = cdp.calls.map((c) => c.method).toSet(); // what TabSecurity really calls
    expect(sent, {'Security.enable', 'Security.disable'});
    final header = File('third_party/webview_flutter_windows/windows/util/cdp_policy.h').readAsStringSync();
    Set<String> listed(String name) {
      final start = header.indexOf('$name[] = {');
      final end = header.indexOf('};', start);
      return RegExp(r'"([A-Za-z.]+)"').allMatches(header.substring(start, end)).map((m) => m[1]!).toSet();
    }

    expect(listed('kAllowedCdpMethods'), containsAll(sent));
    expect(listed('kAllowedCdpEvents'), containsAll(kSecurityEvents));
    // Read-only domain: no way to change security behaviour or run script.
    final allowed = listed('kAllowedCdpMethods');
    expect(allowed.where((m) => m.startsWith('Security.')).toSet(), {'Security.enable', 'Security.disable'});
    expect(allowed, isNot(contains('Security.setIgnoreCertificateErrors')));
    expect(allowed, isNot(contains('Security.handleCertificateError')));
    expect(allowed, isNot(contains('Runtime.evaluate')));
  });

  test('the app wires the lock to the engine report, not to the address scheme', () {
    final main = File('lib/main.dart').readAsStringSync();
    // The tab's transport subscribes to the event (a native subscription cannot be added later).
    expect(main, contains('...kSecurityEvents,'));
    // The tracker follows the tab's address and load state.
    expect(main, contains('tab.security.pageUrlChanged(url);'));
    expect(main, contains('tab.security.pageFinishedLoading();'));
    expect(main, contains('unawaited(_armSecurity(tab));'));
    // The lock icon is derived from the engine's report.
    expect(main, contains('connectionView(url: tab.url, state: tab.security.state, loading: tab.isLoading)'));
    // The old guess (https means lock) must not come back.
    expect(RegExp(r"scheme == 'https'\s*\?\s*Icons\.lock").hasMatch(main), isFalse);
    expect(main, isNot(contains('_isHttpConnection')));
    // A sleeping tab drops what it knew about its old webview.
    expect(main, contains('security.detach();'));
  });

  test('a hung enable does not block the tracker from receiving events', () async {
    cdp.hangs.add('Security.enable');
    unawaited(sec.attach(cdp));
    await _settle();
    cdp.emit(_event, _report('secure'));
    await _settle();
    expect(sec.state?.level, SecurityLevel.secure);
  });
}
