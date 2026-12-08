import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/passphrase_strength.dart';
import 'package:saboor_browser/security/vault_crypto.dart';

void main() {
  PassphraseStrength s(String p) => estimatePassphrase(p);

  group('estimatePassphrase: what is accepted', () {
    test('ordinary passphrases people really use', () {
      for (final p in [
        'correct horse battery staple',
        'correct horse battery', // three words: the lowest a phrase gets
        'a brand new long passphrase',
        'correct horse battery stapl3',
        'purple monkey dishwasher',
        'my dog Rex ate 3 red socks',
        'Tr0ub4dor&3x',
        '9fK#2vQ!xL8m',
        'blue-fox-jumps-over-lazy-dogs',
        'пароль для моего браузера', // not only Latin letters
        'ünïcödé phrase with accents',
      ]) {
        expect(s(p).acceptable, isTrue, reason: '$p -> ${s(p).bits}');
      }
    });

    test('a long random-looking string is strong', () {
      expect(s('9fK#2vQ!xL8mZp4@wR7&tY1^').level, PassphraseLevel.strong);
    });
  });

  group('estimatePassphrase: what is turned away', () {
    test('repeats, runs, keyboard walks and repeating units', () {
      for (final p in [
        'aaaaaaaaaaaa',
        'abcdefghijkl',
        'zyxwvutsrqpo',
        'abcabcabcabc',
        '121212121212',
        '123456789012',
        '012345678901',
        '000000000001',
        'qwertyuiopas',
        'asdfghjklzxc',
        'poiuytrewqlk',
        'monkeymonkeymonkey',
        'passwordpassword',
      ]) {
        expect(s(p).acceptable, isFalse, reason: '$p -> ${s(p).bits}');
      }
    });

    test('well-known passwords with something tacked on', () {
      for (final p in [
        'password1234',
        'Password12345',
        'iloveyou12345',
        'letmein123456',
        'welcome123456',
        'sunshine sunshine',
        'cinderbrowser1',
      ]) {
        expect(s(p).acceptable, isFalse, reason: '$p -> ${s(p).bits}');
      }
    });

    test('empty text scores zero', () {
      final e = s('');
      expect(e.bits, 0);
      expect(e.level, PassphraseLevel.weak);
      expect(e.acceptable, isFalse);
    });
  });

  group('estimatePassphrase: how it scores', () {
    test('more words are always worth more', () {
      var last = 0.0;
      for (final p in [
        'correct horse battery',
        'correct horse battery staple',
        'correct horse battery staple window',
        'correct horse battery staple window planet',
      ]) {
        expect(s(p).bits, greaterThan(last), reason: p);
        last = s(p).bits;
      }
    });

    test('mixing in digits and symbols is worth more than letters alone', () {
      expect(s('correct horse battery stapl3!').bits,
          greaterThan(s('correct horse battery staple').bits));
    });

    test('a repeating unit counts once', () {
      expect(s('abXY12abXY12abXY12').bits, closeTo(s('abXY12').bits, 0.001));
    });

    test('repeated characters cost nothing after the first', () {
      expect(s('baaaaaaaaaaaaaaac').bits, closeTo(s('bac').bits, 0.001));
    });

    test('levels follow the bits', () {
      expect(PassphraseLevel.values.map((l) => l.name),
          ['weak', 'fair', 'good', 'strong']);
      final weak = s('abcdefghijkl');
      final fair = s('correct horse battery');
      final good = s('correct horse battery staple window');
      final strong = s('9fK#2vQ!xL8mZp4@wR7&tY1^');
      expect(weak.level, PassphraseLevel.weak);
      expect(fair.level, PassphraseLevel.fair);
      expect(good.level, PassphraseLevel.good);
      expect(strong.level, PassphraseLevel.strong);
      expect(weak.bits, lessThan(kMinPassphraseBits));
      expect(fair.bits, greaterThanOrEqualTo(kMinPassphraseBits));
    });

    test('case does not hide a pattern', () {
      expect(s('ABCDEFGHIJKL').acceptable, isFalse);
      expect(s('PaSsWoRdPaSsWoRd').acceptable, isFalse);
    });
  });

  group('estimatePassphrase: robustness', () {
    test('never throws and stays fast on odd or huge input', () {
      final sw = Stopwatch()..start();
      for (final p in [
        '\u0000' * 20,
        '🙂' * 20,
        '🙂 ' * 40,
        'x' * 100000,
        'ab' * 50000,
        List.generate(20000, (i) => 'w$i').join(' '),
        '\u202Ereverse\u200B',
        'a\nb\nc\nd\ne\nf\ng\nh',
      ]) {
        expect(() => estimatePassphrase(p), returnsNormally);
      }
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });

    test('is deterministic', () {
      expect(s('correct horse battery staple').bits,
          s('correct horse battery staple').bits);
    });
  });

  group('VaultCrypto.validatePassphrase', () {
    test('keeps the original rules and messages', () {
      expect(VaultCrypto.validatePassphrase('short'), 'Use at least 12 characters.');
      expect(VaultCrypto.validatePassphrase('a' * 257), 'Passphrase is too long.');
      expect(VaultCrypto.validatePassphrase('aaaaaaaaaaaaaaaa'),
          'Passphrase cannot be one repeated character.');
      expect(VaultCrypto.validatePassphrase('Password1234'),
          'That passphrase is too common.');
      expect(VaultCrypto.validatePassphrase('            x'),
          'Passphrase cannot be mostly spaces.');
    });

    test('turns away easy-to-guess passphrases with a helpful message', () {
      final problem = VaultCrypto.validatePassphrase('abcdefghijkl');
      expect(problem, contains('too easy to guess'));
      expect(problem, contains('words'));
      expect(VaultCrypto.validatePassphrase('monkeymonkeymonkey'), isNotNull);
    });

    test('accepts what people sensibly choose', () {
      for (final p in [
        'correct horse battery staple',
        'a brand new long passphrase',
        'correct horse battery',
        'Tr0ub4dor&3x',
      ]) {
        expect(VaultCrypto.validatePassphrase(p), isNull, reason: p);
      }
    });

    test('refuses a passphrase containing the user\'s e-mail name', () {
      const p = 'my jane.doe secret words here';
      expect(VaultCrypto.validatePassphrase(p), isNull);
      for (final hint in ['jane.doe', 'JANE.DOE', '  jane.doe ', 'secret']) {
        expect(
          VaultCrypto.validatePassphrase(p, personal: [hint]),
          contains('e-mail name'),
          reason: hint,
        );
      }
    });

    test('ignores hints that are too short or empty', () {
      const p = 'my jane.doe secret words here';
      for (final hint in ['', ' ', 'jo', 'my', 'abc']) {
        expect(VaultCrypto.validatePassphrase(p, personal: [hint]), isNull,
            reason: "'$hint'");
      }
    });

    test('is not applied when unlocking: any text just fails to unlock', () async {
      // Vaults made under older, looser rules must keep opening, so the
      // unlock path must never judge the passphrase.
      final setup = await VaultCrypto.createVault(
        userId: 'u',
        passphrase: 'correct horse battery staple',
        params: const KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1),
      );
      for (final weak in ['a', 'abcdefghijkl', 'aaaaaaaaaaaa', '']) {
        expect(
          await VaultCrypto.unlockWithPassphrase(
            userId: 'u',
            passphrase: weak,
            bundle: setup.bundle,
          ),
          isNull,
          reason: "'$weak'",
        );
      }
    });
  });
}
