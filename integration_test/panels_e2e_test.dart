import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saboor_browser/main.dart' as app;
import 'package:saboor_browser/services/app_services.dart';
import 'package:saboor_browser/services/favicon_service.dart';
import 'package:saboor_browser/ui/chrome/tab_chip.dart';

/// Drives the real app (its own throwaway profile "e2e") against the real
/// WebView2: a real site's icon in its tab, the Firefox-style site panel, a
/// real "clear site data" through DevTools, and the menu panel.
///
/// The app itself uses no network port. This test plants and checks a cookie
/// from outside, so it needs the engine's debugging port, which exists only
/// with the opt-in: run with CINDER_DEVTOOLS=1.
///
/// Run: $env:CINDER_DEVTOOLS='1'; flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/panels_e2e_test.dart

/// Minimal DevTools client for the check: runs [steps] against the first page.
Future<T> _withPage<T>(int port, Future<T> Function(Future<Map<String, dynamic>> Function(String, [Map<String, dynamic>?]) send) steps) async {
  final http = HttpClient();
  final req = await http.getUrl(Uri.parse('http://127.0.0.1:$port/json/version'));
  final body = await (await req.close()).transform(utf8.decoder).join();
  http.close();
  final ws = await WebSocket.connect((jsonDecode(body) as Map)['webSocketDebuggerUrl'] as String);
  final pending = <int, Completer<Map<String, dynamic>>>{};
  ws.listen((d) {
    final m = jsonDecode(d as String) as Map<String, dynamic>;
    final c = pending.remove(m['id']);
    if (c != null) c.complete((m['result'] as Map?)?.cast<String, dynamic>() ?? {});
  });
  var id = 0;
  Future<Map<String, dynamic>> raw(String method, Map<String, dynamic>? params, [String? session]) {
    final n = ++id;
    final c = Completer<Map<String, dynamic>>();
    pending[n] = c;
    ws.add(jsonEncode({'id': n, 'method': method, 'params': ?params, 'sessionId': ?session}));
    return c.future.timeout(const Duration(seconds: 10));
  }

  final targets = await raw('Target.getTargets', null);
  final page = (targets['targetInfos'] as List).cast<Map>().firstWhere((t) => t['type'] == 'page' && '${t['url']}'.startsWith('https://www.wikipedia.org'));
  final att = await raw('Target.attachToTarget', {'targetId': page['targetId'], 'flatten': true});
  final session = att['sessionId'] as String;
  try {
    return await steps((method, [params]) => raw(method, params, session));
  } finally {
    await ws.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpFor(WidgetTester t, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, {int secs = 40, String? what}) async {
    final end = DateTime.now().add(Duration(seconds: secs));
    while (DateTime.now().isBefore(end)) {
      if (ok()) return;
      await t.pump(const Duration(milliseconds: 100));
    }
    throw TimeoutException('timed out waiting for ${what ?? 'condition'}');
  }

  testWidgets('favicon in tab, site panel, clear site data, menu panel', (tester) async {
    // The runner hands the DevTools port to the app as an entrypoint argument,
    // which a test entrypoint does not receive: take it from the engine's own
    // browser arguments instead (same value).
    final port = RegExp(r'--remote-debugging-port=(\d+)')
        .firstMatch(Platform.environment['WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS'] ?? '')
        ?.group(1);
    await app.main(['--profile=e2e', if (port != null) '--cinder-devtools-port=$port']);
    await pumpFor(tester, const Duration(seconds: 3));

    // Typing does not reach the real text input under the integration binding,
    // so open the site from its start-page tile (tapping a tile navigates).
    await tester.tap(find.text('Wikipedia').first);
    await pumpFor(tester, const Duration(seconds: 2));

    // The site's own icon replaces the letter tile in its tab.
    await pumpFor(tester, const Duration(seconds: 8));
    await until(tester, () => FaviconService.instance.iconFor('wikipedia.org') != null, secs: 20, what: 'wikipedia favicon');
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(
      find.descendant(of: find.byType(TabChip), matching: find.byType(Image)),
      findsOneWidget,
      reason: 'tab shows the real icon',
    );

    // Firefox-style site panel from the lock icon. The lock comes from the
    // engine's own security report, so wait for it: if WebView2 never reports,
    // this is where that shows ("Connection not confirmed").
    final lock = find.byTooltip('Connection secure · site information');
    await until(tester, () => lock.evaluate().isNotEmpty, secs: 20, what: 'the engine to report a secure connection');
    expect(lock, findsOneWidget);
    await tester.tap(lock);
    await pumpFor(tester, const Duration(milliseconds: 600));
    expect(find.text('Connection secure'), findsOneWidget);
    expect(find.text('Cinder is on guard'), findsOneWidget);
    expect(find.text('Clear cookies and site data'), findsOneWidget);
    expect(find.text('Privacy settings'), findsOneWidget);

    // Real clear-site-data over DevTools. First plant a cookie the page can see.
    final devPort = AppServices.launch.devToolsPort;
    expect(
      devPort,
      greaterThan(0),
      reason: 'the debugging port is opt-in: run with CINDER_DEVTOOLS=1',
    );
    Future<List<String>> cookieNames() => _withPage(devPort, (send) async {
          final r = await send('Network.getCookies', {'urls': ['https://www.wikipedia.org/']});
          return [for (final c in (r['cookies'] as List? ?? const [])) '${(c as Map)['name']}'];
        });
    await tester.runAsync(() => _withPage(devPort, (send) async {
          await send('Network.setCookie', {'name': 'cinder_e2e', 'value': '1', 'url': 'https://www.wikipedia.org/'});
        }));
    expect((await tester.runAsync(cookieNames))!, contains('cinder_e2e'), reason: 'test cookie planted');
    await tester.tap(find.text('Clear cookies and site data'));
    await pumpFor(tester, const Duration(milliseconds: 600));
    expect(find.textContaining('Clear cookies and site data for www.wikipedia.org?'), findsOneWidget);
    await tester.tap(find.text('Clear data'));
    await until(
      tester,
      () =>
          find.textContaining('Cleared cookies and site data for www.wikipedia.org').evaluate().isNotEmpty ||
          find.textContaining('Could not clear data').evaluate().isNotEmpty,
      secs: 20,
      what: 'clear-data result',
    );
    expect(find.textContaining('Cleared cookies and site data for www.wikipedia.org'), findsOneWidget);
    expect((await tester.runAsync(cookieNames))!, isNot(contains('cinder_e2e')), reason: 'cookie really deleted');

    // Menu panel with Ash.
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Open menu'));
    await pumpFor(tester, const Duration(milliseconds: 600));
    expect(find.text('Ash has your back'), findsOneWidget);
    expect(find.text('Ctrl+T'), findsOneWidget);
    // Key simulation is not available under the desktop integration binding: click away instead.
    await tester.tapAt(const Offset(40, 500));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(find.text('Ash has your back'), findsNothing);
  });
}
