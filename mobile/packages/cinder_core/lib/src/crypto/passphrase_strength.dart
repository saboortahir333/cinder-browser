import 'dart:math';

/// How hard a sync passphrase is to guess, as a rough estimate.
///
/// This is a heuristic, not a measurement. Nobody can know how a person chose
/// their passphrase, so it assumes the *worst plausible* case for each kind of
/// text and then removes credit for the patterns people lean on:
///
///  * a phrase of words (letters with at least two spaces, hyphens or
///    underscores) is worth about 2 bits per character, because real words are
///    far more predictable than random letters;
///  * letters only, with no separators, about 3 bits per character;
///  * anything with digits or symbols mixed in, 80% of what its character set
///    would give if every character were random;
///  * repeated characters, repeating units (`abcabcabc`), runs of consecutive
///    characters (`abcd`, `4321`) and keyboard runs (`qwerty`, `asdf`) are
///    free after their first two characters, and a few well-known fragments
///    (`password`, `iloveyou`, ...) are worth only a few bits.
///
/// The estimate can be wrong in both directions: a cleverly guessable phrase
/// (a famous quote, a lyric) will score well, and 12 truly random lowercase
/// letters score as "just acceptable" even though they are stronger than that.
/// It exists to turn away the obviously weak and to show the user a direction,
/// and it is the Argon2id cost and the server never seeing the key material
/// that protect the rest. Run only when a passphrase is chosen, never when one
/// is entered to unlock.
const double kMinPassphraseBits = 36;

enum PassphraseLevel { weak, fair, good, strong }

class PassphraseStrength {
  const PassphraseStrength(this.bits, this.level);

  /// Estimated guessing effort, in bits (each extra bit doubles it).
  final double bits;

  final PassphraseLevel level;

  /// Whether it may be used as a sync passphrase.
  bool get acceptable => level != PassphraseLevel.weak;
}

PassphraseLevel _levelFor(double bits) {
  if (bits < kMinPassphraseBits) return PassphraseLevel.weak;
  if (bits < 50) return PassphraseLevel.fair;
  if (bits < 70) return PassphraseLevel.good;
  return PassphraseLevel.strong;
}

// Fragments that appear in a huge share of real passwords. Each is worth a
// fixed few bits instead of its length.
const List<String> _commonFragments = [
  'password',
  'passw0rd',
  'qwerty',
  'letmein',
  'iloveyou',
  'welcome',
  'admin',
  'login',
  'monkey',
  'dragon',
  'football',
  'baseball',
  'sunshine',
  'princess',
  'cinder',
  'browser',
  '123456',
];
const double _fragmentBits = 6;

const List<String> _keyboardRows = [
  'qwertyuiop',
  'asdfghjkl',
  'zxcvbnm',
  '1234567890',
];

final RegExp _phraseChars = RegExp(r'^[\p{L}\s\-_]+$', unicode: true);
final RegExp _separator = RegExp(r'[\s\-_]');

/// Estimates [passphrase]; see the library notes for what it does and does not
/// mean.
PassphraseStrength estimatePassphrase(String passphrase) {
  if (passphrase.isEmpty) {
    return const PassphraseStrength(0, PassphraseLevel.weak);
  }

  // A repeating unit counts once: 'abcabcabc' is worth 'abc'.
  final text = _repeatingUnit(passphrase);

  var fragmentBits = 0.0;
  var lowered = text.toLowerCase();
  for (final f in _commonFragments) {
    if (lowered.contains(f)) {
      lowered = lowered.replaceAll(f, '');
      fragmentBits += _fragmentBits;
    }
  }

  final paid = _paidCharacters(lowered.runes.toList());

  final double perChar;
  if (_phraseChars.hasMatch(passphrase)) {
    final separators = _separator.allMatches(passphrase).length;
    perChar = separators >= 2 ? 2.0 : 3.0;
  } else {
    perChar = log(_poolSize(passphrase)) / ln2 * 0.8;
  }

  final bits = paid * perChar + fragmentBits;
  return PassphraseStrength(bits, _levelFor(bits));
}

/// The shortest unit that, repeated whole, gives [s]; [s] itself if none.
String _repeatingUnit(String s) {
  final runes = s.runes.toList();
  final n = runes.length;
  for (var p = 1; p <= n ~/ 2; p++) {
    if (n % p != 0) continue;
    var same = true;
    for (var i = p; i < n; i++) {
      if (runes[i] != runes[i - p]) {
        same = false;
        break;
      }
    }
    if (same) return String.fromCharCodes(runes.sublist(0, p));
  }
  return s;
}

/// Counts characters that carry information: a repeat of the previous
/// character, and the third and later characters of a run that keeps stepping
/// the same way through the alphabet, the digits or a keyboard row, are free.
int _paidCharacters(List<int> runes) {
  var paid = 0;
  int? prev;
  var prevStep = 0;
  for (final c in runes) {
    if (prev == null) {
      paid++;
      prev = c;
      continue;
    }
    if (c == prev) {
      // Repeat: free, and it does not break a run.
      continue;
    }
    final step = _step(prev, c);
    if (step != 0 && step == prevStep) {
      // Continues a run in the same direction: free.
    } else {
      paid++;
    }
    prevStep = step;
    prev = c;
  }
  return paid;
}

/// +1 / -1 when [b] follows / precedes [a] in the character set or along a
/// keyboard row, otherwise 0.
int _step(int a, int b) {
  final d = b - a;
  if (d == 1 || d == -1) return d;
  final ca = String.fromCharCode(a);
  final cb = String.fromCharCode(b);
  for (final row in _keyboardRows) {
    final ia = row.indexOf(ca);
    final ib = row.indexOf(cb);
    if (ia >= 0 && ib >= 0 && (ia - ib).abs() == 1) return ib - ia;
  }
  return 0;
}

/// Size of the character set the passphrase draws from.
int _poolSize(String s) {
  var pool = 0;
  if (RegExp(r'[a-z]').hasMatch(s)) pool += 26;
  if (RegExp(r'[A-Z]').hasMatch(s)) pool += 26;
  if (RegExp(r'[0-9]').hasMatch(s)) pool += 10;
  if (RegExp(r'[\x20-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]').hasMatch(s)) pool += 33;
  if (s.runes.any((r) => r > 127)) pool += 100;
  return max(pool, 10);
}
