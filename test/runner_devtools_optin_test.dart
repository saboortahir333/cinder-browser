import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Windows runner is C++ that these tests cannot run, so they read its
/// source: the engine's loopback DevTools port must exist only behind the
/// explicit opt-in, and nothing else may ever open one.
void main() {
  final main = File('windows/runner/main.cpp').readAsStringSync();

  group('runner: the engine debugging port is opt-in', () {
    test('the port flags appear exactly once, inside the opt-in block', () {
      const flag = '--remote-debugging-port=';
      expect(flag.allMatches(main), hasLength(1));
      final at = main.indexOf(flag);
      final guard = main.lastIndexOf('if (devtools_enabled)', at);
      expect(guard, isNonNegative, reason: 'flag must follow the opt-in check');
      // Nothing closes the guarded block between the check and the flag.
      final between = main.substring(guard, at);
      expect(between.contains('}'), isFalse, reason: 'flag is inside the if');
    });

    test('the opt-in is the flag or CINDER_DEVTOOLS=1, nothing ambient', () {
      expect(main, contains('"--cinder-devtools"'));
      expect(main, contains('"CINDER_DEVTOOLS"'));
      // It starts closed.
      expect(main, contains('bool devtools_enabled = false;'));
    });

    test('a port typed on the command line is stripped, not trusted', () {
      expect(main, contains('rfind("--cinder-devtools-port=", 0) != 0'));
    });

    test('only the runner hands the port to the app, only when enabled', () {
      final push = main.indexOf('"--cinder-devtools-port=" + devtools_port');
      expect(push, isNonNegative);
      final guard = main.lastIndexOf('if (devtools_enabled)', push);
      expect(guard, isNonNegative);
      expect(main.substring(guard, push), isNot(contains('}')));
    });

    test('the engine argument variable is always rewritten', () {
      // Writing it unconditionally clears anything inherited from the shell.
      final put = main.indexOf('_putenv_s("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"');
      expect(put, isNonNegative);
      final lineStart = main.lastIndexOf('\n', put) + 1;
      expect(
        main.substring(lineStart, put).trim(),
        '::',
        reason: 'a plain statement, not nested in a condition on the same line',
      );
      // And not inside an open guard: the nearest earlier block header must
      // already be closed.
      final lastOpen = main.lastIndexOf('{', put);
      final lastClose = main.lastIndexOf('}', put);
      expect(lastClose, greaterThan(lastOpen));
    });
  });

  group('no other code opens an engine debugging port', () {
    test('no source file outside the runner names the port flag', () {
      final offenders = <String>[];
      for (final root in const [
        'lib',
        'windows',
        'third_party/webview_flutter_windows/lib',
        'third_party/webview_flutter_windows/windows',
      ]) {
        final dir = Directory(root);
        if (!dir.existsSync()) continue;
        for (final f in dir.listSync(recursive: true).whereType<File>()) {
          final p = f.path.replaceAll('\\', '/');
          if (p.endsWith('windows/runner/main.cpp')) continue;
          if (p.contains('/flutter/ephemeral/')) continue;
          if (!RegExp(r'\.(dart|cc|cpp|h|cmake|txt|rc|manifest)$').hasMatch(p)) {
            continue;
          }
          final text = f.readAsStringSync();
          if (text.contains('--remote-debugging-port') ||
              text.contains('--remote-debugging-pipe') ||
              text.contains('remote-debugging-address')) {
            offenders.add(p);
          }
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
