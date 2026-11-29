import 'dart:math';

/// What a generated password should contain.
class GeneratorOptions {
  const GeneratorOptions({
    this.length = 20,
    this.lower = true,
    this.upper = true,
    this.digits = true,
    this.symbols = true,
    this.avoidAmbiguous = false,
  });

  static const int minLength = 8;
  static const int maxLength = 128;

  final int length;
  final bool lower;
  final bool upper;
  final bool digits;
  final bool symbols;

  /// Leave out look-alike characters (I l 1 O 0 o) for passwords that will be
  /// typed by hand.
  final bool avoidAmbiguous;

  GeneratorOptions copyWith({
    int? length,
    bool? lower,
    bool? upper,
    bool? digits,
    bool? symbols,
    bool? avoidAmbiguous,
  }) => GeneratorOptions(
    length: length ?? this.length,
    lower: lower ?? this.lower,
    upper: upper ?? this.upper,
    digits: digits ?? this.digits,
    symbols: symbols ?? this.symbols,
    avoidAmbiguous: avoidAmbiguous ?? this.avoidAmbiguous,
  );

  bool get hasAnyClass => lower || upper || digits || symbols;
}

/// Generates passwords with the operating system's cryptographically secure
/// random source (`Random.secure()`), never `Random()`.
class PasswordGenerator {
  PasswordGenerator._();

  static const String lowerChars = 'abcdefghijklmnopqrstuvwxyz';
  static const String upperChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String digitChars = '0123456789';

  /// Symbols that survive being pasted into forms, URLs, CSV and shells: no
  /// quotes, backslash, space, angle brackets, backtick or pipe.
  static const String symbolChars = '!@#%^&*-_=+?.:;,';
  static const String _ambiguous = 'Il1O0o';

  /// The characters one class contributes, honouring [avoidAmbiguous].
  static List<String> _pool(String chars, bool avoidAmbiguous) => [
    for (final c in chars.split(''))
      if (!avoidAmbiguous || !_ambiguous.contains(c)) c,
  ];

  /// A new password. Every selected class appears at least once; the rest is
  /// drawn uniformly from all selected classes; the result is shuffled.
  static String generate(GeneratorOptions options, {Random? random}) {
    if (!options.hasAnyClass) {
      throw ArgumentError('Select at least one kind of character.');
    }
    final rng = random ?? Random.secure();
    final classes = <List<String>>[
      if (options.lower) _pool(lowerChars, options.avoidAmbiguous),
      if (options.upper) _pool(upperChars, options.avoidAmbiguous),
      if (options.digits) _pool(digitChars, options.avoidAmbiguous),
      if (options.symbols) _pool(symbolChars, options.avoidAmbiguous),
    ];
    final length = options.length.clamp(
      max(GeneratorOptions.minLength, classes.length),
      GeneratorOptions.maxLength,
    );
    final all = [for (final c in classes) ...c];
    final out = <String>[
      for (final c in classes) c[rng.nextInt(c.length)],
    ];
    while (out.length < length) {
      out.add(all[rng.nextInt(all.length)]);
    }
    // Fisher-Yates, so the guaranteed characters are not always at the front.
    for (var i = out.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = out[i];
      out[i] = out[j];
      out[j] = t;
    }
    return out.join();
  }

  /// Entropy of a password drawn the way [generate] does, in bits (a slight
  /// over-estimate of the "at least one of each" rule, which costs ~2 bits).
  static double entropyBits(GeneratorOptions options) {
    var size = 0;
    if (options.lower) size += _pool(lowerChars, options.avoidAmbiguous).length;
    if (options.upper) size += _pool(upperChars, options.avoidAmbiguous).length;
    if (options.digits) size += _pool(digitChars, options.avoidAmbiguous).length;
    if (options.symbols) {
      size += _pool(symbolChars, options.avoidAmbiguous).length;
    }
    if (size < 2) return 0;
    final length = options.length.clamp(
      GeneratorOptions.minLength,
      GeneratorOptions.maxLength,
    );
    return length * (log(size) / ln2);
  }
}

enum PasswordStrength { weak, fair, good, strong }

class StrengthResult {
  const StrengthResult(this.strength, this.bits, this.hints);

  final PasswordStrength strength;

  /// A conservative guess of how many guesses an attacker needs, in bits.
  final double bits;
  final List<String> hints;
}

/// A quick, offline estimate of how hard a password is to guess. It is a
/// guide for badges and hints in the UI, not a guarantee.
class PasswordStrengthMeter {
  PasswordStrengthMeter._();

  static const Set<String> _common = {
    '123456', '123456789', '12345678', '12345', '1234567', '1234567890',
    'password', 'password1', 'password123', 'passw0rd', 'p@ssw0rd', 'qwerty',
    'qwerty123', 'qwertyuiop', 'abc123', 'abcd1234', '111111', '000000',
    '123123', '654321', 'iloveyou', 'admin', 'admin123', 'letmein',
    'welcome', 'welcome1', 'monkey', 'dragon', 'football', 'baseball',
    'sunshine', 'princess', 'login', 'master', 'hello', 'freedom', 'whatever',
    'trustno1', 'shadow', 'superman', 'batman', '1q2w3e4r', '1qaz2wsx',
    'zaq12wsx', 'qazwsx', 'asdfgh', 'asdfghjkl', 'zxcvbnm', 'changeme',
    'default', 'secret', 'guest', 'test', 'test123', 'testing', 'root',
    'toor', 'pass', 'pass123', 'letmein123', 'google', 'facebook', 'cinder',
  };

  static const List<String> _runs = [
    'abcdefghijklmnopqrstuvwxyz',
    '01234567890',
    'qwertyuiopasdfghjklzxcvbnm',
    'qazwsxedcrfvtgbyhnujmikolp',
  ];

  static StrengthResult evaluate(String password) {
    final hints = <String>[];
    if (password.isEmpty) {
      return const StrengthResult(PasswordStrength.weak, 0, ['Empty']);
    }
    final lower = password.toLowerCase();
    if (_common.contains(lower)) {
      return const StrengthResult(PasswordStrength.weak, 4, [
        'One of the most common passwords',
      ]);
    }
    var pool = 0;
    if (RegExp(r'[a-z]').hasMatch(password)) pool += 26;
    if (RegExp(r'[A-Z]').hasMatch(password)) pool += 26;
    if (RegExp(r'[0-9]').hasMatch(password)) pool += 10;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) pool += 33;
    if (pool == 0) pool = 26;
    var bits = password.length * (log(pool) / ln2);

    // Repeats ("aaaa") and sequences ("abcd", "1234", "qwer") add little.
    final repeats = RegExp(r'(.)\1{2,}').allMatches(password);
    var repeated = 0;
    for (final m in repeats) {
      repeated += m.end - m.start - 1;
    }
    if (repeated > 0) {
      bits -= repeated * (log(pool) / ln2);
      hints.add('Repeated characters');
    }
    var sequential = 0;
    for (final run in _runs) {
      for (final candidate in [run, run.split('').reversed.join()]) {
        for (var i = 0; i + 4 <= lower.length; i++) {
          if (candidate.contains(lower.substring(i, i + 4))) sequential++;
        }
      }
    }
    if (sequential > 0) {
      bits -= sequential * 4;
      hints.add('Contains a common sequence');
    }
    // A common word with a number on the end is still a common word.
    final stem = lower.replaceAll(RegExp(r'[0-9!@#$%^&*._-]+$'), '');
    if (stem != lower && _common.contains(stem)) {
      bits = min(bits, 18);
      hints.add('A common password with a few extra characters');
    }
    if (password.length < 8) hints.add('Shorter than 8 characters');
    if (password.length < 12 && hints.isEmpty) {
      hints.add('Longer is stronger');
    }
    if (bits < 0) bits = 0;
    final strength = bits < 40
        ? PasswordStrength.weak
        : bits < 60
        ? PasswordStrength.fair
        : bits < 80
        ? PasswordStrength.good
        : PasswordStrength.strong;
    return StrengthResult(strength, bits, hints);
  }
}
