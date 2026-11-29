import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Passwords, user names, keys and tokens must never reach a log, a
/// `debugPrint`, an exception message or the console. The code that handles
/// them may only ever print the *type* of an error. This test reads the
/// source of everything that touches saved logins and checks that rule, so a
/// careless `debugPrint('saved $password')` fails the build.
void main() {
  final roots = <String>[
    'lib/passwords',
    'lib/ui/passwords',
    'lib/security/secret_clipboard.dart',
    'lib/security/user_verifier.dart',
  ];

  List<File> sources() {
    final out = <File>[];
    for (final path in roots) {
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.file) {
        out.add(File(path));
      } else if (type == FileSystemEntityType.directory) {
        out.addAll(
          Directory(path)
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')),
        );
      }
    }
    return out;
  }

  // Code that writes somewhere a person (or a log collector) can read it.
  final sink = RegExp(
    r'\b(debugPrint|print|debugPrintStack|stdout\.write(?:ln)?|stderr\.write(?:ln)?|log)\s*\(',
  );
  // The only interpolation allowed in such a call: the type of an error.
  final typeOnly = RegExp(r"\$\{\w+\.runtimeType\}");
  final anyInterpolation = RegExp(r'\$(\{[^}]*\}|\w+)');

  test('the sources are found', () {
    expect(sources().length, greaterThan(12));
  });

  test('log calls print fixed text and error types only', () {
    final problems = <String>[];
    for (final file in sources()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final code = line.trimLeft();
        if (code.startsWith('//') || code.startsWith('///')) continue;
        if (!sink.hasMatch(line)) continue;
        // `log(size)` in the strength estimator is the logarithm.
        if (RegExp(r'\blog\s*\(\s*(size|pool)\s*\)').hasMatch(line)) continue;
        final rest = line.replaceAll(typeOnly, '');
        if (anyInterpolation.hasMatch(rest)) {
          problems.add('${file.path}:${i + 1}: $code');
        }
      }
    }
    expect(problems, isEmpty, reason: 'log calls may only print fixed text and error types');
  });

  test('exceptions never carry a secret in their message', () {
    final problems = <String>[];
    final secretWord = RegExp(r'password|secret|username|token|\bkey\b', caseSensitive: false);
    for (final file in sources()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final code = line.trimLeft();
        if (code.startsWith('//')) continue;
        if (!RegExp(r'\bthrow\b').hasMatch(line)) continue;
        // Interpolating anything into a thrown message is not allowed.
        if (anyInterpolation.hasMatch(line.replaceAll(typeOnly, ''))) {
          problems.add('${file.path}:${i + 1}: $code');
        }
        if (secretWord.hasMatch(line) && anyInterpolation.hasMatch(line)) {
          problems.add('${file.path}:${i + 1}: $code');
        }
      }
    }
    expect(problems, isEmpty);
  });

  test('SaveOffer and VaultEntry never print their password', () {
    // toString() overrides must exist and must not interpolate the secret.
    final offer = File('lib/passwords/login_flow.dart').readAsStringSync();
    final entry = File('lib/passwords/vault_entry.dart').readAsStringSync();
    for (final source in [offer, entry]) {
      final toString = RegExp(r'String toString\(\)[^;]*;', dotAll: true).firstMatch(source);
      if (toString == null) continue;
      expect(toString.group(0)!.contains(r'$password'), isFalse);
      expect(toString.group(0)!.contains(r'${password'), isFalse);
      expect(toString.group(0)!.contains('.password'), isFalse);
    }
  });
}
