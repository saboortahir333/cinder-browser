import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `--dart-define=CINDER_NO_SHIELDS=true` (docs/performance.md) must really take
/// filtering out of the request path. The flag is a compile-time constant read in
/// one place, `_anyShieldOn`, which every shield attach site asks first. These
/// checks read the source, so the flag cannot silently go dead again.
void main() {
  final src = File('lib/main.dart').readAsStringSync();

  test('the flag is read from the build environment exactly once', () {
    expect(RegExp(r"bool\.fromEnvironment\('CINDER_NO_SHIELDS'\)").allMatches(src), hasLength(1));
  });

  test('the flag switches off _anyShieldOn, the gate for every shield', () {
    final getter = RegExp(r'bool get _anyShieldOn =>([^;]*);').firstMatch(src);
    expect(getter, isNotNull);
    expect(getter!.group(1), contains('!_shieldsCompiledOut'));
  });

  test('no code path creates a request filter without asking _anyShieldOn first', () {
    final creations = RegExp(r'_requestFilter \?\?= RequestFilter\(').allMatches(src).toList();
    expect(creations, isNotEmpty);
    for (final m in creations) {
      final before = src.substring((m.start - 600).clamp(0, src.length), m.start);
      expect(
        before.contains('_anyShieldOn'),
        isTrue,
        reason: 'a RequestFilter is created at offset ${m.start} without checking _anyShieldOn',
      );
    }
  });
}
