import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/diagnostics/devtools_attach.dart';
import 'package:saboor_browser/rendering/compat_service.dart';

import 'support/fake_cdp.dart';

CompatRenderService _engine(FakeCdp fake) =>
    CompatRenderService(port: 5000, connect: (_) async => fake);

void main() {
  group('resolveDevToolsAttach', () {
    test('the start page gets a plain note, not an error', () async {
      final fake = FakeCdp();
      final r = await resolveDevToolsAttach(
        engine: _engine(fake),
        port: 5000,
        tabId: 'tab1',
        tabUrl: '', // a new tab showing the start page
        mark: (_) async {},
      );
      expect(r, isA<DevToolsNeedsPage>());
      expect((r as DevToolsNeedsPage).message, kDevToolsNeedsPageMessage);
      expect(r.message, isNot(contains('No debuggable')));
      // It never even talks to the engine.
      expect(fake.calls, isEmpty);
    });

    test('about:blank is treated like the start page', () async {
      final r = await resolveDevToolsAttach(
        engine: _engine(FakeCdp()),
        port: 5000,
        tabId: 'tab1',
        tabUrl: 'about:blank',
        mark: (_) async {},
      );
      expect(r, isA<DevToolsNeedsPage>());
    });

    test(
      "attaches even when the shown URL differs from the engine's",
      () async {
        // Cinder shows "https://x.test" (no slash); the engine reports
        // "https://x.test/". The old URL comparison failed on exactly this.
        final markers = <String>[];
        final r = await resolveDevToolsAttach(
          engine: _engine(FakeCdp()),
          port: 5000,
          tabId: 'tab1',
          tabUrl: 'https://x.test',
          mark: (m) async => markers.add(m),
        );
        expect(markers, ['cinder-tab:tab1']);
        expect(r, isA<DevToolsReady>());
        expect(
          (r as DevToolsReady).frontendUrl,
          'http://127.0.0.1:5000/devtools/inspector.html'
          '?ws=127.0.0.1:5000/devtools/page/T1',
        );
      },
    );

    test("never picks Cinder's own DevTools frontend as the page", () async {
      final r = await resolveDevToolsAttach(
        engine: _engine(FakeCdp()),
        port: 5000,
        tabId: 'tab1',
        tabUrl: 'https://x.test/',
        mark: (_) async {},
      );
      expect((r as DevToolsReady).frontendUrl, isNot(contains('/DT')));
    });

    test('a page the engine cannot find is a real failure', () async {
      final r = await resolveDevToolsAttach(
        engine: _engine(FakeCdp()..hasTarget = false),
        port: 5000,
        tabId: 'tab1',
        tabUrl: 'https://x.test/',
        mark: (_) async {},
      );
      expect(r, isA<DevToolsFailed>());
      expect((r as DevToolsFailed).message, contains('reloading'));
    });

    test('an unreachable engine is a failure, not a crash', () async {
      final r = await resolveDevToolsAttach(
        engine: CompatRenderService(port: 5000, connect: (_) async => null),
        port: 5000,
        tabId: 'tab1',
        tabUrl: 'https://x.test/',
        mark: (_) async {},
      );
      expect(r, isA<DevToolsFailed>());
    });

    test('no DevTools port means unavailable', () async {
      final r = await resolveDevToolsAttach(
        engine: _engine(FakeCdp()),
        port: 0,
        tabId: 'tab1',
        tabUrl: 'https://x.test/',
        mark: (_) async {},
      );
      expect(r, isA<DevToolsFailed>());
    });

    test('a marking script failure does not stop the lookup', () async {
      // mark() throwing must not abort: the URL fallback can still match.
      final r = await resolveDevToolsAttach(
        engine: _engine(FakeCdp()),
        port: 5000,
        tabId: 'tab1',
        tabUrl: 'https://x.test/',
        mark: (_) async => throw StateError('page not ready'),
      );
      expect(r, isA<DevToolsReady>());
    });
  });

  test("the marking script keeps the page's own window.name", () {
    final s = markTabScript('cinder-tab:abc');
    expect(s, contains("'cinder-tab:abc|'+window.name"));
    expect(s, startsWith("if(!window.name.startsWith('cinder-tab:abc|'))"));
  });
}
