import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/diagnostics/devtools_attach.dart';
import 'package:saboor_browser/rendering/cdp_connection.dart';

import 'support/fake_cdp.dart';

Future<CdpTransport?> Function() _tab(FakeCdp fake) =>
    () async => fake;

Future<DevToolsAttach> _resolve(
  Future<CdpTransport?> Function() transport, {
  int port = 5000,
  String url = 'https://x.test/',
}) => resolveDevToolsAttach(transport: transport, port: port, tabUrl: url);

void main() {
  group('resolveDevToolsAttach', () {
    test('the start page gets a plain note, not an error', () async {
      final fake = FakeCdp();
      final r = await _resolve(_tab(fake), url: ''); // a new tab on the start page
      expect(r, isA<DevToolsNeedsPage>());
      expect((r as DevToolsNeedsPage).message, kDevToolsNeedsPageMessage);
      expect(r.message, isNot(contains('No debuggable')));
      // It never even talks to the engine.
      expect(fake.calls, isEmpty);
    });

    test('about:blank is treated like the start page', () async {
      final r = await _resolve(_tab(FakeCdp()), url: 'about:blank');
      expect(r, isA<DevToolsNeedsPage>());
    });

    test("asks the tab itself for its target, whatever address it shows", () async {
      // Cinder shows "https://x.test" (no slash); the engine reports
      // "https://x.test/". The id comes from the tab's own connection, so the
      // address never matters (and no script is run in the page).
      final fake = FakeCdp();
      final r = await _resolve(_tab(fake), url: 'https://x.test');
      expect(r, isA<DevToolsReady>());
      expect(
        (r as DevToolsReady).frontendUrl,
        'http://127.0.0.1:5000/devtools/inspector.html'
        '?ws=127.0.0.1:5000/devtools/page/T1',
      );
      final call = fake.calls.single;
      expect(call.method, 'Target.getTargetInfo');
      expect(call.params, anyOf(isNull, isEmpty), reason: 'no target id given');
      expect(call.session, isNull);
    });

    test('a page the engine reports nothing for is a real failure', () async {
      final r = await _resolve(_tab(FakeCdp()..hasTarget = false));
      expect(r, isA<DevToolsFailed>());
      expect((r as DevToolsFailed).message, contains('reloading'));
    });

    test('an engine error is a failure, not a crash', () async {
      final r = await _resolve(_tab(FakeCdp()..failures.add('Target.getTargetInfo')));
      expect(r, isA<DevToolsFailed>());
      expect((r as DevToolsFailed).message, contains('Could not reach'));
    });

    test('a tab with no engine connection is a failure', () async {
      final r = await _resolve(() async => null);
      expect(r, isA<DevToolsFailed>());
      expect((r as DevToolsFailed).message, contains('Could not reach'));
    });

    test('an id that is not safe to put in an address is refused', () async {
      final fake = FakeCdp()
        ..replies['Target.getTargetInfo'] = {
          'targetInfo': {'targetId': 'T1/../../json/close'},
        };
      final r = await _resolve(_tab(fake));
      expect(r, isA<DevToolsFailed>());
      expect((r as DevToolsFailed).message, contains('unusable id'));
    });

    test('no DevTools port means unavailable, without asking the engine', () async {
      final fake = FakeCdp();
      final r = await _resolve(_tab(fake), port: 0);
      expect(r, isA<DevToolsFailed>());
      expect(fake.calls, isEmpty);
    });
  });
}
