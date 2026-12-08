import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saboor_browser/main.dart' as app;
import 'package:saboor_browser/services/app_services.dart';

/// A normal launch of Cinder must not open any network listener: the request
/// shield, site-data clearing, the memory probe and the compatibility renderer
/// all use each web view's in-process DevTools connection, so the engine's
/// loopback debugging port stays closed unless the user starts Cinder with
/// `--cinder-devtools` (or CINDER_DEVTOOLS=1).
///
/// The check lists every TCP listener owned by this process or any of its
/// descendants (the WebView2 browser, GPU and renderer processes). A listener
/// of the test's own is opened first as a positive control, so a detector that
/// silently finds nothing cannot pass.
///
/// Run WITHOUT CINDER_DEVTOOLS set:
///   flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/no_loopback_listener_e2e_test.dart

/// "address:port pid=N" for each TCP listener in [rootPid]'s process tree.
Future<List<String>> _listenersInTree(int rootPid) async {
  final script = '''
\$ids = @($rootPid)
\$all = Get-CimInstance Win32_Process | Select-Object ProcessId, ParentProcessId
do {
  \$n = @(\$all | Where-Object { (\$ids -contains \$_.ParentProcessId) -and (\$ids -notcontains \$_.ProcessId) } | ForEach-Object { \$_.ProcessId })
  \$ids += \$n
} while (\$n.Count -gt 0)
Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
  Where-Object { \$ids -contains \$_.OwningProcess } |
  ForEach-Object { "\$(\$_.LocalAddress):\$(\$_.LocalPort) pid=\$(\$_.OwningProcess)" }
''';
  final r = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    script,
  ]);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return '${r.stdout}'
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpFor(WidgetTester t, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a normal launch opens no listener, even after loading a page', (
    tester,
  ) async {
    expect(
      Platform.environment['CINDER_DEVTOOLS'],
      isNot('1'),
      reason: 'run this check without the DevTools opt-in',
    );
    await app.main(['--profile=e2e']);
    expect(AppServices.launch.devToolsPort, 0);
    expect(
      Platform.environment['WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS'] ?? '',
      isNot(contains('remote-debugging')),
      reason: 'the runner must not pass a debugging port to the engine',
    );
    await pumpFor(tester, const Duration(seconds: 3));

    // Load a real page so the shield, the memory probe and everything else
    // that talks to the engine are running.
    await tester.tap(find.text('Wikipedia').first);
    await pumpFor(tester, const Duration(seconds: 10));

    // Positive control: the detector must see a listener we open ourselves.
    final control = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(control.close);
    final withControl = (await tester.runAsync(() => _listenersInTree(pid)))!;
    expect(
      withControl.where((l) => l.contains(':${control.port} ')),
      isNotEmpty,
      reason: 'the listener check can see a listener: $withControl',
    );
    await control.close();

    final listeners = (await tester.runAsync(() => _listenersInTree(pid)))!;
    expect(
      listeners,
      isEmpty,
      reason: 'no TCP listener may exist in the browser process tree',
    );
  });
}
