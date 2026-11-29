import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/password_generator.dart';

void main() {
  group('PasswordGenerator', () {
    test('default password is 20 chars with every class', () {
      final p = PasswordGenerator.generate(const GeneratorOptions());
      expect(p.length, 20);
      expect(RegExp(r'[a-z]').hasMatch(p), isTrue);
      expect(RegExp(r'[A-Z]').hasMatch(p), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(p), isTrue);
      expect(RegExp(r'[^A-Za-z0-9]').hasMatch(p), isTrue);
    });

    test('every selected class always appears (many draws)', () {
      for (var i = 0; i < 400; i++) {
        final p = PasswordGenerator.generate(
          const GeneratorOptions(length: 8),
          random: Random(i),
        );
        expect(RegExp(r'[a-z]').hasMatch(p), isTrue, reason: p);
        expect(RegExp(r'[A-Z]').hasMatch(p), isTrue, reason: p);
        expect(RegExp(r'[0-9]').hasMatch(p), isTrue, reason: p);
        expect(RegExp(r'[^A-Za-z0-9]').hasMatch(p), isTrue, reason: p);
      }
    });

    test('unselected classes never appear', () {
      for (var i = 0; i < 100; i++) {
        final p = PasswordGenerator.generate(
          const GeneratorOptions(upper: false, symbols: false, length: 30),
        );
        expect(RegExp(r'^[a-z0-9]+$').hasMatch(p), isTrue, reason: p);
      }
      final digitsOnly = PasswordGenerator.generate(
        const GeneratorOptions(lower: false, upper: false, symbols: false),
      );
      expect(RegExp(r'^[0-9]+$').hasMatch(digitsOnly), isTrue);
    });

    test('ambiguous characters are left out on request', () {
      for (var i = 0; i < 200; i++) {
        final p = PasswordGenerator.generate(
          const GeneratorOptions(avoidAmbiguous: true, length: 40),
        );
        expect(RegExp('[Il1O0o]').hasMatch(p), isFalse, reason: p);
      }
    });

    test('length is clamped to the allowed range', () {
      expect(PasswordGenerator.generate(const GeneratorOptions(length: 2)).length, 8);
      expect(PasswordGenerator.generate(const GeneratorOptions(length: 5000)).length, 128);
    });

    test('symbols are safe to paste into forms and CSV', () {
      for (var i = 0; i < 100; i++) {
        final p = PasswordGenerator.generate(const GeneratorOptions(length: 64));
        for (final bad in ['"', "'", '\\', ' ', '<', '>', '`', '|', '\n']) {
          expect(p.contains(bad), isFalse, reason: p);
        }
      }
    });

    test('nothing selected is refused', () {
      expect(
        () => PasswordGenerator.generate(
          const GeneratorOptions(lower: false, upper: false, digits: false, symbols: false),
        ),
        throwsArgumentError,
      );
    });

    test('passwords do not repeat (secure random)', () {
      final seen = <String>{};
      for (var i = 0; i < 300; i++) {
        seen.add(PasswordGenerator.generate(const GeneratorOptions()));
      }
      expect(seen.length, 300);
    });

    test('characters are roughly uniform over a large sample', () {
      final counts = <String, int>{};
      const options = GeneratorOptions(
        digits: false,
        symbols: false,
        upper: false,
        length: 128,
      );
      for (var i = 0; i < 400; i++) {
        for (final c in PasswordGenerator.generate(options).split('')) {
          counts[c] = (counts[c] ?? 0) + 1;
        }
      }
      expect(counts.length, 26);
      final total = counts.values.reduce((a, b) => a + b);
      final expected = total / 26;
      for (final n in counts.values) {
        expect(n, inInclusiveRange(expected * 0.85, expected * 1.15));
      }
    });

    test('entropy estimate grows with length and pool', () {
      final small = PasswordGenerator.entropyBits(const GeneratorOptions(length: 8, symbols: false));
      final big = PasswordGenerator.entropyBits(const GeneratorOptions(length: 24));
      expect(big, greaterThan(small));
      expect(big, greaterThan(120));
    });
  });

  group('PasswordStrengthMeter', () {
    StrengthResult s(String p) => PasswordStrengthMeter.evaluate(p);

    test('common passwords are weak', () {
      expect(s('password').strength, PasswordStrength.weak);
      expect(s('123456').strength, PasswordStrength.weak);
      expect(s('Password1').strength, PasswordStrength.weak);
      expect(s('qwerty123').strength, PasswordStrength.weak);
    });

    test('short and repetitive passwords are weak', () {
      expect(s('abc').strength, PasswordStrength.weak);
      expect(s('aaaaaaaaaaaa').strength, PasswordStrength.weak);
      expect(s('abcdefgh').strength, PasswordStrength.weak);
      expect(s('').strength, PasswordStrength.weak);
    });

    test('long random passwords are strong', () {
      final p = PasswordGenerator.generate(const GeneratorOptions(length: 20));
      expect(s(p).strength, PasswordStrength.strong);
    });

    test('a long passphrase is at least good', () {
      expect(
        s('correct horse battery staple').strength.index,
        greaterThanOrEqualTo(PasswordStrength.good.index),
      );
    });

    test('hints explain the problem', () {
      expect(s('aaaa1111').hints, isNotEmpty);
      expect(s('short').hints, isNotEmpty);
    });
  });
}
