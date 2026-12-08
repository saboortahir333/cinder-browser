import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:saboor_browser/security/passphrase_strength.dart';

/// End-to-end encryption primitives for Cinder cloud sync.
///
/// Threat model: Supabase (operators, backups, a database breach, a leaked
/// service key) must learn nothing about browsing data. Therefore:
///
///  * A random 256-bit **master key** (MK) encrypts all records. It is
///    generated on-device and only ever uploaded *wrapped* (encrypted).
///  * The wrapping key is derived from the user's **sync passphrase** with
///    Argon2id, so the server cannot unwrap the MK or brute-force cheaply.
///  * A second wrapped copy is protected by a high-entropy **recovery key**
///    shown once at setup, so a forgotten passphrase is not fatal.
///  * Every record is AES-256-GCM encrypted with a per-kind subkey (HKDF) and
///    a fresh random nonce. The record's identity (user, profile, kind, id) is
///    bound as AAD, so the server cannot swap ciphertexts between rows, users
///    or kinds without detection.
class VaultCrypto {
  VaultCrypto._();

  static const int formatVersion = 1;
  static final AesGcm _aes = AesGcm.with256bits();

  /// Size of the recovery key for new vaults: 256 bits. Quantum search
  /// (Grover) halves the effective strength of a symmetric key, so the
  /// original 160 bits would have left about 80.
  static const int recoveryKeyBytes = 32;

  /// Vaults made before the change have a 160-bit recovery key. They are still
  /// accepted when typed in, and unlock exactly as before.
  static const int _legacyRecoveryKeyBytes = 20;

  /// Argon2id settings for new vaults: 64 MiB, 3 passes, one lane. This is the
  /// memory/time pair of RFC 9106's reduced-memory recommendation (the RFC
  /// also uses 4 lanes; we use one because the pure-Dart implementation runs
  /// lanes one after another, so extra lanes would only cost time). About 0.4 s
  /// on a current PC. Stored with the key bundle, so it can be raised again
  /// without breaking old vaults.
  ///
  /// Vaults made before this was raised (19 MiB, 2 passes: the OWASP minimum)
  /// still open with the values stored in their bundle, and are moved to this
  /// setting by [upgradeKdf] the next time they are unlocked.
  static const KdfParams defaultKdf = KdfParams(
    memoryKib: 65536,
    iterations: 3,
    parallelism: 1,
  );

  // Hard ceilings so a hostile server cannot make us burn unbounded
  // memory/CPU by returning absurd Argon2 parameters.
  static const int _maxMemoryKib = 262144; // 256 MiB
  static const int _maxIterations = 10;
  static const int _maxParallelism = 8;

  // Floors stay at the original minimum on purpose: raising them would lock
  // out every vault created with the old default.
  static const int _minMemoryKib = 19456;
  static const int _minIterations = 2;

  /// Creates a brand-new vault: random MK, wrapped by [passphrase] and by a
  /// freshly generated recovery key.
  static Future<VaultSetup> createVault({
    required String userId,
    required String passphrase,
    KdfParams params = defaultKdf,
  }) async {
    final passphraseError = validatePassphrase(passphrase);
    if (passphraseError != null) throw ArgumentError(passphraseError);
    _validateParams(params);

    final masterKey = _randomBytes(32);
    final salt = _randomBytes(16);
    final recoveryBytes = _randomBytes(recoveryKeyBytes);

    final kek = await _deriveKek(passphrase, salt, params);
    final wrapped = await _wrap(
      masterKey,
      kek,
      _wrapAad('pass', userId),
    );
    final recoveryKek = await _recoveryKek(recoveryBytes);
    final recoveryWrapped = await _wrap(
      masterKey,
      recoveryKek,
      _wrapAad('recovery', userId),
    );

    return VaultSetup(
      bundle: KeyBundle(
        kdfSalt: _b64(salt),
        params: params,
        wrappedMasterKey: wrapped,
        recoveryWrappedMasterKey: recoveryWrapped,
      ),
      masterKey: masterKey,
      recoveryKey: _formatRecoveryKey(recoveryBytes),
    );
  }

  /// Returns the master key, or `null` when the passphrase is wrong or the
  /// bundle was tampered with (GCM authentication failure).
  static Future<Uint8List?> unlockWithPassphrase({
    required String userId,
    required String passphrase,
    required KeyBundle bundle,
  }) async {
    _validateParams(bundle.params);
    final salt = _unb64(bundle.kdfSalt);
    if (salt == null || salt.length < 16) return null;
    final kek = await _deriveKek(passphrase, salt, bundle.params);
    return _unwrap(bundle.wrappedMasterKey, kek, _wrapAad('pass', userId));
  }

  /// Unlocks with the recovery key printed at setup.
  static Future<Uint8List?> unlockWithRecoveryKey({
    required String userId,
    required String recoveryKey,
    required KeyBundle bundle,
  }) async {
    final wrapped = bundle.recoveryWrappedMasterKey;
    if (wrapped == null) return null;
    final bytes = _parseRecoveryKey(recoveryKey);
    if (bytes == null) return null;
    final kek = await _recoveryKek(bytes);
    return _unwrap(wrapped, kek, _wrapAad('recovery', userId));
  }

  /// Re-wraps the existing master key under a new passphrase. Records do not
  /// need re-encryption because the MK itself is unchanged.
  static Future<KeyBundle> changePassphrase({
    required String userId,
    required Uint8List masterKey,
    required String newPassphrase,
    required KeyBundle current,
    KdfParams params = defaultKdf,
  }) async {
    final error = validatePassphrase(newPassphrase);
    if (error != null) throw ArgumentError(error);
    _validateParams(params);
    final salt = _randomBytes(16);
    final kek = await _deriveKek(newPassphrase, salt, params);
    return KeyBundle(
      kdfSalt: _b64(salt),
      params: params,
      wrappedMasterKey: await _wrap(masterKey, kek, _wrapAad('pass', userId)),
      recoveryWrappedMasterKey: current.recoveryWrappedMasterKey,
    );
  }

  /// Whether a bundle's key derivation is weaker than [defaultKdf] in memory
  /// or passes. A vault that is already stronger is never made weaker.
  static bool needsKdfUpgrade(KdfParams current) =>
      current.memoryKib < defaultKdf.memoryKib ||
      current.iterations < defaultKdf.iterations;

  /// Re-wraps the master key under the same passphrase with a fresh salt and
  /// at least the strength of [defaultKdf], keeping every setting that was
  /// already stronger. Returns `null` when [current] is already strong enough.
  ///
  /// Call it only after [unlockWithPassphrase] succeeded with [passphrase]
  /// (so the passphrase is known to be right and is not re-checked against
  /// today's policy, which a vault made under an older policy may not meet).
  /// The recovery-key copy is carried over untouched, and the new wrapping is
  /// opened again in memory before it is returned, so a bundle that could not
  /// be unlocked is never handed out.
  static Future<KeyBundle?> upgradeKdf({
    required String userId,
    required String passphrase,
    required Uint8List masterKey,
    required KeyBundle current,
  }) async {
    if (masterKey.length != 32) {
      throw ArgumentError('The master key must be 32 bytes.');
    }
    if (!needsKdfUpgrade(current.params)) return null;
    final params = KdfParams(
      memoryKib: max(current.params.memoryKib, defaultKdf.memoryKib),
      iterations: max(current.params.iterations, defaultKdf.iterations),
      parallelism: max(current.params.parallelism, defaultKdf.parallelism),
    );
    _validateParams(params);
    final salt = _randomBytes(16);
    final kek = await _deriveKek(passphrase, salt, params);
    final aad = _wrapAad('pass', userId);
    final wrapped = await _wrap(masterKey, kek, aad);
    final check = await _unwrap(wrapped, kek, aad);
    if (check == null || !_sameBytes(check, masterKey)) {
      throw StateError('Re-wrapped key did not verify.');
    }
    return KeyBundle(
      kdfSalt: _b64(salt),
      params: params,
      wrappedMasterKey: wrapped,
      recoveryWrappedMasterKey: current.recoveryWrappedMasterKey,
    );
  }

  /// Makes a new recovery key and the master key wrapped under it, without
  /// changing anything stored. The caller shows [RecoveryRotation.recoveryKey]
  /// to the user and stores [RecoveryRotation.wrappedMasterKey] only after the
  /// user has confirmed they saved it; until then the current key keeps
  /// working. The passphrase wrapping is not touched.
  ///
  /// [masterKey] is copied first thing: it can be wiped by a sign-out while
  /// this runs, and wrapping a zeroed key would lock the user out. The new
  /// wrapping is opened again in memory before it is returned.
  static Future<RecoveryRotation> createRecoveryRotation({
    required String userId,
    required Uint8List masterKey,
    required KeyBundle current,
  }) async {
    if (masterKey.length != 32) {
      throw ArgumentError('The master key must be 32 bytes.');
    }
    final key = Uint8List.fromList(masterKey);
    try {
      final recoveryBytes = _randomBytes(recoveryKeyBytes);
      final kek = await _recoveryKek(recoveryBytes);
      final aad = _wrapAad('recovery', userId);
      final wrapped = await _wrap(key, kek, aad);
      final check = await _unwrap(wrapped, kek, aad);
      if (check == null || !_sameBytes(check, key)) {
        throw StateError('Re-wrapped key did not verify.');
      }
      return RecoveryRotation(
        recoveryKey: _formatRecoveryKey(recoveryBytes),
        wrappedMasterKey: wrapped,
        previousWrappedMasterKey: current.recoveryWrappedMasterKey,
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Encrypts [plaintext] into a self-describing envelope string.
  static Future<String> encryptRecord({
    required Uint8List masterKey,
    required String userId,
    required String profileId,
    required String kind,
    required String recordId,
    required String plaintext,
  }) async {
    final key = await _recordKey(masterKey, kind);
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      aad: _recordAad(userId, profileId, kind, recordId),
    );
    return _envelope(box);
  }

  /// Decrypts a record. Returns `null` on ANY failure (wrong key, tampering,
  /// row-swap, malformed input) - callers must treat null as "discard".
  static Future<String?> decryptRecord({
    required Uint8List masterKey,
    required String userId,
    required String profileId,
    required String kind,
    required String recordId,
    required String envelope,
  }) async {
    try {
      final box = _openEnvelope(envelope);
      if (box == null) return null;
      final key = await _recordKey(masterKey, kind);
      final clear = await _aes.decrypt(
        box,
        secretKey: key,
        aad: _recordAad(userId, profileId, kind, recordId),
      );
      return utf8.decode(clear);
    } catch (_) {
      return null;
    }
  }

  /// Returns a human-readable problem, or `null` when acceptable.
  ///
  /// This judges a passphrase being *chosen* (vault creation, passphrase
  /// change). It must never be applied to one typed to unlock: vaults made
  /// under earlier, looser rules have to keep opening.
  ///
  /// [personal] are words tied to this user, such as the part of the e-mail
  /// address before the `@`; a passphrase that contains one (4+ characters) is
  /// refused.
  static String? validatePassphrase(
    String passphrase, {
    List<String> personal = const [],
  }) {
    if (passphrase.length < 12) {
      return 'Use at least 12 characters.';
    }
    if (passphrase.length > 256) return 'Passphrase is too long.';
    if (RegExp(r'^(.)\1+$').hasMatch(passphrase)) {
      return 'Passphrase cannot be one repeated character.';
    }
    final lower = passphrase.toLowerCase();
    const weak = [
      'password1234',
      '123456789012',
      'qwertyuiopas',
      'letmein12345',
      'iloveyou1234',
      'cinderbrowser',
    ];
    if (weak.contains(lower)) return 'That passphrase is too common.';
    if (passphrase.trim().length < 12) {
      return 'Passphrase cannot be mostly spaces.';
    }
    for (final hint in personal) {
      final h = hint.trim().toLowerCase();
      if (h.length >= 4 && lower.contains(h)) {
        return 'Your passphrase should not contain your e-mail name.';
      }
    }
    if (!estimatePassphrase(passphrase).acceptable) {
      return 'That passphrase is too easy to guess. Use four or five '
          'unrelated words, or mix in digits and symbols.';
    }
    return null;
  }

  // -- internals ------------------------------------------------------------

  static void _validateParams(KdfParams p) {
    if (p.memoryKib < _minMemoryKib ||
        p.memoryKib > _maxMemoryKib ||
        p.iterations < _minIterations ||
        p.iterations > _maxIterations ||
        p.parallelism < 1 ||
        p.parallelism > _maxParallelism) {
      throw ArgumentError('Unsafe key-derivation parameters.');
    }
  }

  static Future<SecretKey> _deriveKek(
    String passphrase,
    Uint8List salt,
    KdfParams p,
  ) async {
    final pass = utf8.encode(passphrase);
    final memory = p.memoryKib;
    final iterations = p.iterations;
    final parallelism = p.parallelism;
    // Argon2id is deliberately slow; keep it off the UI isolate.
    final bytes = await Isolate.run(() async {
      final kdf = Argon2id(
        memory: memory,
        iterations: iterations,
        parallelism: parallelism,
        hashLength: 32,
      );
      final key = await kdf.deriveKey(
        secretKey: SecretKey(pass),
        nonce: salt,
      );
      return Uint8List.fromList(await key.extractBytes());
    });
    return SecretKey(bytes);
  }

  static Future<SecretKey> _recoveryKek(Uint8List recoveryBytes) {
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(recoveryBytes),
      nonce: utf8.encode('cinder/recovery/salt/v1'),
      info: utf8.encode('cinder/recovery/kek/v1'),
    );
  }

  static Future<SecretKey> _recordKey(Uint8List masterKey, String kind) {
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(masterKey),
      nonce: utf8.encode('cinder/record/salt/v1'),
      info: utf8.encode('cinder/record/key/v1/$kind'),
    );
  }

  static List<int> _wrapAad(String slot, String userId) =>
      utf8.encode('cinder|v$formatVersion|wrap|$slot|$userId');

  static List<int> _recordAad(
    String userId,
    String profileId,
    String kind,
    String recordId,
  ) => utf8.encode(
    'cinder|v$formatVersion|rec|$userId|$profileId|$kind|$recordId',
  );

  static Future<String> _wrap(
    Uint8List masterKey,
    SecretKey kek,
    List<int> aad,
  ) async {
    final box = await _aes.encrypt(masterKey, secretKey: kek, aad: aad);
    return _envelope(box);
  }

  static Future<Uint8List?> _unwrap(
    String envelope,
    SecretKey kek,
    List<int> aad,
  ) async {
    try {
      final box = _openEnvelope(envelope);
      if (box == null) return null;
      final clear = await _aes.decrypt(box, secretKey: kek, aad: aad);
      if (clear.length != 32) return null;
      return Uint8List.fromList(clear);
    } catch (_) {
      return null;
    }
  }

  static String _envelope(SecretBox box) =>
      'v$formatVersion.${_b64(box.nonce)}.${_b64(box.cipherText)}.${_b64(box.mac.bytes)}';

  static SecretBox? _openEnvelope(String envelope) {
    if (envelope.length > 400000) return null;
    final parts = envelope.split('.');
    if (parts.length != 4 || parts[0] != 'v$formatVersion') return null;
    final nonce = _unb64(parts[1]);
    final cipher = _unb64(parts[2]);
    final mac = _unb64(parts[3]);
    if (nonce == null || cipher == null || mac == null) return null;
    if (nonce.length != 12 || mac.length != 16) return null;
    return SecretBox(cipher, nonce: nonce, mac: Mac(mac));
  }

  static Uint8List _randomBytes(int n) {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rng.nextInt(256)));
  }

  static String _b64(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List? _unb64(String s) {
    try {
      final padded = s + '=' * ((4 - s.length % 4) % 4);
      return Uint8List.fromList(base64Url.decode(padded));
    } catch (_) {
      return null;
    }
  }

  // Crockford-style base32 (no I, L, O, U) in groups of 4 for easy transcription.
  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  // Characters in the written key: 20 bytes (160 bits) -> 32, 32 bytes
  // (256 bits) -> 52. 256 is not a multiple of 5, so the last character
  // carries 1 key bit and 4 zero padding bits.
  static const Map<int, int> _recoveryCharsToBytes = {
    32: _legacyRecoveryKeyBytes,
    52: recoveryKeyBytes,
  };

  static String _formatRecoveryKey(Uint8List bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bits += 8;
      while (bits >= 5) {
        out.write(_alphabet[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) {
      // Left-align the leftover bits in a final character, padded with zeros.
      out.write(_alphabet[(buffer << (5 - bits)) & 31]);
    }
    final raw = out.toString();
    final groups = <String>[];
    for (var i = 0; i < raw.length; i += 4) {
      groups.add(raw.substring(i, min(i + 4, raw.length)));
    }
    return groups.join('-');
  }

  /// Splits a written recovery key into lines of [groupsPerLine] groups, for
  /// showing it on screen without it wrapping in the middle of a group. The
  /// copy that goes to the clipboard stays the single dashed line; spaces and
  /// line breaks are ignored when a key is typed or pasted back.
  static List<String> recoveryKeyLines(String key, {int groupsPerLine = 4}) {
    assert(groupsPerLine > 0);
    final groups = key.split('-').where((g) => g.isNotEmpty).toList();
    final lines = <String>[];
    for (var i = 0; i < groups.length; i += groupsPerLine) {
      lines.add(groups.sublist(i, min(i + groupsPerLine, groups.length)).join('-'));
    }
    return lines;
  }

  static Uint8List? _parseRecoveryKey(String input) {
    final cleaned = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    final expectedBytes = _recoveryCharsToBytes[cleaned.length];
    if (expectedBytes == null) return null;
    final bytes = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in cleaned.split('')) {
      final v = _alphabet.indexOf(ch);
      if (v < 0) return null;
      buffer = (buffer << 5) | v;
      bits += 5;
      if (bits >= 8) {
        bytes.add((buffer >> (bits - 8)) & 0xFF);
        bits -= 8;
        buffer &= (1 << bits) - 1;
      }
    }
    // Whatever is left over is padding and must be zero, so a key has exactly
    // one written form (a mistyped last character is caught, not ignored).
    if (buffer != 0) return null;
    return bytes.length == expectedBytes ? Uint8List.fromList(bytes) : null;
  }
}

class KdfParams {
  const KdfParams({
    required this.memoryKib,
    required this.iterations,
    required this.parallelism,
  });

  final int memoryKib;
  final int iterations;
  final int parallelism;
}

/// What is stored server-side in `user_keys` (never the passphrase, never the
/// plaintext master key).
class KeyBundle {
  const KeyBundle({
    required this.kdfSalt,
    required this.params,
    required this.wrappedMasterKey,
    this.recoveryWrappedMasterKey,
  });

  final String kdfSalt;
  final KdfParams params;
  final String wrappedMasterKey;
  final String? recoveryWrappedMasterKey;

  /// The same bundle with its recovery-key copy replaced.
  KeyBundle copyWithRecovery(String recoveryWrapped) => KeyBundle(
    kdfSalt: kdfSalt,
    params: params,
    wrappedMasterKey: wrappedMasterKey,
    recoveryWrappedMasterKey: recoveryWrapped,
  );

  Map<String, dynamic> toRow() => {
    'kdf': 'argon2id',
    'kdf_salt': kdfSalt,
    'kdf_memory_kib': params.memoryKib,
    'kdf_iterations': params.iterations,
    'kdf_parallelism': params.parallelism,
    'wrapped_master_key': wrappedMasterKey,
    'recovery_wrapped_master_key': recoveryWrappedMasterKey,
  };

  static KeyBundle? fromRow(Map<String, dynamic> row) {
    try {
      return KeyBundle(
        kdfSalt: row['kdf_salt'] as String,
        params: KdfParams(
          memoryKib: row['kdf_memory_kib'] as int,
          iterations: row['kdf_iterations'] as int,
          parallelism: row['kdf_parallelism'] as int,
        ),
        wrappedMasterKey: row['wrapped_master_key'] as String,
        recoveryWrappedMasterKey: row['recovery_wrapped_master_key'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A new recovery key, ready to be shown and then stored.
class RecoveryRotation {
  const RecoveryRotation({
    required this.recoveryKey,
    required this.wrappedMasterKey,
    required this.previousWrappedMasterKey,
  });

  /// Show to the user exactly once; never persist or log it.
  final String recoveryKey;

  /// The master key wrapped under [recoveryKey]; this is what gets stored.
  final String wrappedMasterKey;

  /// The recovery copy this replaces (`null` if the vault had none), used to
  /// store the new one only if nothing else changed it in the meantime.
  final String? previousWrappedMasterKey;
}

class VaultSetup {
  const VaultSetup({
    required this.bundle,
    required this.masterKey,
    required this.recoveryKey,
  });

  final KeyBundle bundle;
  final Uint8List masterKey;

  /// Show to the user exactly once; never persist or log it.
  final String recoveryKey;
}
