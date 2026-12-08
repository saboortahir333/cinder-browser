import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/vault_crypto.dart';

void main() {
  const user = '11111111-1111-1111-1111-111111111111';
  const pass = 'correct horse battery staple';

  late VaultSetup setup;

  setUpAll(() async {
    setup = await VaultCrypto.createVault(userId: user, passphrase: pass);
  });

  group('vault key wrapping', () {
    test('unlocks with the right passphrase', () async {
      final mk = await VaultCrypto.unlockWithPassphrase(
        userId: user,
        passphrase: pass,
        bundle: setup.bundle,
      );
      expect(mk, setup.masterKey);
    });

    test('rejects a wrong passphrase', () async {
      final mk = await VaultCrypto.unlockWithPassphrase(
        userId: user,
        passphrase: 'correct horse battery stapl3',
        bundle: setup.bundle,
      );
      expect(mk, isNull);
    });

    test('bundle is bound to the user id', () async {
      final mk = await VaultCrypto.unlockWithPassphrase(
        userId: '22222222-2222-2222-2222-222222222222',
        passphrase: pass,
        bundle: setup.bundle,
      );
      expect(mk, isNull);
    });

    test('recovery key unlocks and tolerates formatting noise', () async {
      final noisy = setup.recoveryKey.toLowerCase().replaceAll('-', ' ');
      final mk = await VaultCrypto.unlockWithRecoveryKey(
        userId: user,
        recoveryKey: noisy,
        bundle: setup.bundle,
      );
      expect(mk, setup.masterKey);
    });

    test('wrong or malformed recovery key is rejected', () async {
      for (final bad in ['', 'AAAA-BBBB', '!' * 32, 'A' * 32]) {
        final mk = await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: bad,
          bundle: setup.bundle,
        );
        expect(mk, isNull, reason: bad);
      }
    });

    test('changePassphrase keeps the master key and retires the old one', () async {
      final next = await VaultCrypto.changePassphrase(
        userId: user,
        masterKey: setup.masterKey,
        newPassphrase: 'a brand new long passphrase',
        current: setup.bundle,
      );
      final viaNew = await VaultCrypto.unlockWithPassphrase(
        userId: user,
        passphrase: 'a brand new long passphrase',
        bundle: next,
      );
      final viaOld = await VaultCrypto.unlockWithPassphrase(
        userId: user,
        passphrase: pass,
        bundle: next,
      );
      expect(viaNew, setup.masterKey);
      expect(viaOld, isNull);
    });

    test('refuses hostile KDF parameters from a server', () async {
      final hostile = KeyBundle(
        kdfSalt: setup.bundle.kdfSalt,
        params: const KdfParams(
          memoryKib: 8 * 1024 * 1024,
          iterations: 1000,
          parallelism: 64,
        ),
        wrappedMasterKey: setup.bundle.wrappedMasterKey,
      );
      expect(
        () => VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: hostile,
        ),
        throwsArgumentError,
      );
    });
  });

  // The setting every vault used before the default was raised.
  const legacy = KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1);
  const otherUser = '22222222-2222-2222-2222-222222222222';

  group('key derivation strength', () {
    test('the default is at least the RFC 9106 reduced-memory setting', () {
      expect(VaultCrypto.defaultKdf.memoryKib, greaterThanOrEqualTo(64 * 1024));
      expect(VaultCrypto.defaultKdf.iterations, greaterThanOrEqualTo(3));
      expect(VaultCrypto.defaultKdf.parallelism, 1);
    });

    test('the default fits the limits the server table enforces', () {
      // supabase/001_secure_sync.sql: memory 19456..1048576, iterations 2..16,
      // parallelism 1..16. A value outside them would make every new vault
      // fail to save.
      expect(VaultCrypto.defaultKdf.memoryKib, inInclusiveRange(19456, 1048576));
      expect(VaultCrypto.defaultKdf.iterations, inInclusiveRange(2, 16));
      expect(VaultCrypto.defaultKdf.parallelism, inInclusiveRange(1, 16));
    });

    test('a new vault stores the default settings', () {
      final row = setup.bundle.toRow();
      expect(row['kdf_memory_kib'], VaultCrypto.defaultKdf.memoryKib);
      expect(row['kdf_iterations'], VaultCrypto.defaultKdf.iterations);
      expect(row['kdf_parallelism'], VaultCrypto.defaultKdf.parallelism);
    });

    test('a vault made with the old default still unlocks both ways', () async {
      final old = await VaultCrypto.createVault(
        userId: user,
        passphrase: pass,
        params: legacy,
      );
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: old.bundle,
        ),
        old.masterKey,
      );
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: old.recoveryKey,
          bundle: old.bundle,
        ),
        old.masterKey,
      );
    });

    test('settings below the original minimum are still refused', () async {
      expect(
        () => VaultCrypto.createVault(
          userId: user,
          passphrase: pass,
          params: const KdfParams(memoryKib: 8192, iterations: 1, parallelism: 1),
        ),
        throwsArgumentError,
      );
    });

    test('changing the passphrase moves the vault to the default settings', () async {
      final old = await VaultCrypto.createVault(
        userId: user,
        passphrase: pass,
        params: legacy,
      );
      final next = await VaultCrypto.changePassphrase(
        userId: user,
        masterKey: old.masterKey,
        newPassphrase: 'a brand new long passphrase',
        current: old.bundle,
      );
      expect(next.params.memoryKib, VaultCrypto.defaultKdf.memoryKib);
      expect(next.params.iterations, VaultCrypto.defaultKdf.iterations);
    });
  });

  group('upgrading an old vault', () {
    late VaultSetup old;

    setUpAll(() async {
      old = await VaultCrypto.createVault(
        userId: user,
        passphrase: pass,
        params: legacy,
      );
    });

    test('needsKdfUpgrade: weaker in memory or passes, never for stronger', () {
      bool needs(int mem, int it) => VaultCrypto.needsKdfUpgrade(
        KdfParams(memoryKib: mem, iterations: it, parallelism: 1),
      );
      expect(needs(19456, 2), isTrue);
      expect(needs(65536, 2), isTrue, reason: 'passes too low');
      expect(needs(19456, 3), isTrue, reason: 'memory too low');
      expect(needs(65536, 3), isFalse);
      expect(needs(131072, 4), isFalse);
      expect(needs(131072, 3), isFalse);
    });

    test('re-wraps under the same passphrase with the default settings', () async {
      final next = await VaultCrypto.upgradeKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
      );
      expect(next, isNotNull);
      expect(next!.params.memoryKib, VaultCrypto.defaultKdf.memoryKib);
      expect(next.params.iterations, VaultCrypto.defaultKdf.iterations);
      expect(next.kdfSalt, isNot(old.bundle.kdfSalt), reason: 'fresh salt');
      expect(next.wrappedMasterKey, isNot(old.bundle.wrappedMasterKey));

      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: next,
        ),
        old.masterKey,
      );
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: 'correct horse battery stapl3',
          bundle: next,
        ),
        isNull,
      );
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: otherUser,
          passphrase: pass,
          bundle: next,
        ),
        isNull,
        reason: 'still bound to the user',
      );
    });

    test('keeps the recovery key working and untouched', () async {
      final next = await VaultCrypto.upgradeKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
      );
      expect(next!.recoveryWrappedMasterKey, old.bundle.recoveryWrappedMasterKey);
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: old.recoveryKey,
          bundle: next,
        ),
        old.masterKey,
      );
    });

    test('does not change the bundle it was given', () async {
      final salt = old.bundle.kdfSalt;
      final wrapped = old.bundle.wrappedMasterKey;
      await VaultCrypto.upgradeKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
      );
      expect(old.bundle.kdfSalt, salt);
      expect(old.bundle.wrappedMasterKey, wrapped);
      expect(old.bundle.params.memoryKib, 19456);
    });

    test('does nothing for a vault that is already strong enough', () async {
      final next = await VaultCrypto.upgradeKdf(
        userId: user,
        passphrase: pass,
        masterKey: setup.masterKey,
        current: setup.bundle,
      );
      expect(next, isNull);
    });

    test('never lowers a setting that was already stronger', () async {
      // Passes above the default, memory below it, two lanes.
      final mixed = await VaultCrypto.createVault(
        userId: user,
        passphrase: pass,
        params: const KdfParams(memoryKib: 19456, iterations: 4, parallelism: 2),
      );
      final next = await VaultCrypto.upgradeKdf(
        userId: user,
        passphrase: pass,
        masterKey: mixed.masterKey,
        current: mixed.bundle,
      );
      expect(next!.params.memoryKib, VaultCrypto.defaultKdf.memoryKib);
      expect(next.params.iterations, 4);
      expect(next.params.parallelism, 2);
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: next,
        ),
        mixed.masterKey,
      );
    });

    test('rejects a master key of the wrong size', () async {
      for (final size in [0, 16, 31, 33]) {
        await expectLater(
          VaultCrypto.upgradeKdf(
            userId: user,
            passphrase: pass,
            masterKey: Uint8List(size),
            current: old.bundle,
          ),
          throwsArgumentError,
          reason: '$size bytes',
        );
      }
    });

    test('refuses absurd settings instead of burning memory', () async {
      final hostile = KeyBundle(
        kdfSalt: old.bundle.kdfSalt,
        params: const KdfParams(
          memoryKib: 8 * 1024 * 1024,
          iterations: 2,
          parallelism: 1,
        ),
        wrappedMasterKey: old.bundle.wrappedMasterKey,
      );
      await expectLater(
        VaultCrypto.upgradeKdf(
          userId: user,
          passphrase: pass,
          masterKey: old.masterKey,
          current: hostile,
        ),
        throwsArgumentError,
      );
    });
  });

  group('recovery key', () {
    const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

    // Cheap settings: these tests are about the key, not the passphrase.
    Future<VaultSetup> quick() => VaultCrypto.createVault(
      userId: user,
      passphrase: pass,
      params: legacy,
    );

    test('a new key carries 256 bits: 13 groups of 4', () async {
      final key = (await quick()).recoveryKey;
      final groups = key.split('-');
      expect(VaultCrypto.recoveryKeyBytes, 32);
      expect(groups, hasLength(13));
      expect(groups.every((g) => g.length == 4), isTrue, reason: key);
      expect(key.replaceAll('-', '').split('').every(alphabet.contains), isTrue);
    });

    test('the padding bits of a new key are zero', () async {
      // 256 bits = 51 characters + 1 bit; the last character holds that bit
      // in its top position and four zero bits, so it is '0' or 'G'.
      for (var i = 0; i < 12; i++) {
        final key = (await quick()).recoveryKey.replaceAll('-', '');
        expect('0G'.contains(key[key.length - 1]), isTrue, reason: key);
      }
    });

    test('two new vaults never share a key', () async {
      final keys = {for (var i = 0; i < 6; i++) (await quick()).recoveryKey};
      expect(keys, hasLength(6));
    });

    test('unlocks, and tolerates case, spaces, line breaks and look-alikes', () async {
      final s = await quick();
      final key = s.recoveryKey;
      final variants = <String>[
        key,
        key.toLowerCase(),
        key.replaceAll('-', ' '),
        VaultCrypto.recoveryKeyLines(key).join('\n'),
        '  $key  ',
        key.replaceAll('0', 'O').replaceAll('1', 'l'),
      ];
      for (final v in variants) {
        expect(
          await VaultCrypto.unlockWithRecoveryKey(
            userId: user,
            recoveryKey: v,
            bundle: s.bundle,
          ),
          s.masterKey,
          reason: v,
        );
      }
    });

    test('a wrong key, a changed character or a bad length is rejected', () async {
      final s = await quick();
      final key = s.recoveryKey.replaceAll('-', '');
      String swap(String k, int i) {
        final c = k[i] == 'A' ? 'B' : 'A';
        return k.substring(0, i) + c + k.substring(i + 1);
      }

      final bad = <String>[
        swap(key, 0),
        swap(key, 25),
        swap(key, 50),
        key.substring(0, 51), // one character short
        '${key}0', // one character long
        key.substring(0, 32), // a legacy-length prefix of the new key
        '${key.substring(0, 51)}H', // non-zero padding bits
        '${key.substring(0, 51)}1',
        '${key.substring(0, 51)}!',
        '',
      ];
      for (final k in bad) {
        expect(
          await VaultCrypto.unlockWithRecoveryKey(
            userId: user,
            recoveryKey: k,
            bundle: s.bundle,
          ),
          isNull,
          reason: k,
        );
      }
    });

    test('a key is bound to its own vault and user', () async {
      final a = await quick();
      final b = await quick();
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: a.recoveryKey,
          bundle: b.bundle,
        ),
        isNull,
      );
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: otherUser,
          recoveryKey: a.recoveryKey,
          bundle: a.bundle,
        ),
        isNull,
      );
    });

    test('a vault made before the change still opens with its 160-bit key', () async {
      // Produced by the previous version of VaultCrypto.createVault (160-bit
      // recovery key, 19 MiB / t=2 passphrase settings) for the user and
      // passphrase used in this file. Synthetic test data.
      const oldBundle = KeyBundle(
        kdfSalt: 'pD-b6uFZN9yNSTNZLcoxPg',
        params: legacy,
        wrappedMasterKey:
            'v1.I5nW07GH_o8Byr8A.w09kaw2A4lnK7BJI83ZYhrAmtuf9uI85Khb1B6FTeG4.sSKL0hUqonZ_rJDQG7_1tQ',
        recoveryWrappedMasterKey:
            'v1.FNvmF8XX2XzjlJbb.TbS2Rh9QrNciA3TTlsinyojq0bb98I3ECB6tj0s6J-k.KC3iN1MQNJMluBPP-cZvNA',
      );
      const oldRecoveryKey = 'MN6P-GQQ7-HPVK-34CG-C7G3-S0H6-1G13-XGR4';
      const masterKeyHex =
          '165f23857a72b790de59bef96a6be87ce99c2468a7df0e498316c5cb093fc6a6';
      final expected = Uint8List.fromList([
        for (var i = 0; i < masterKeyHex.length; i += 2)
          int.parse(masterKeyHex.substring(i, i + 2), radix: 16),
      ]);

      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: oldRecoveryKey,
          bundle: oldBundle,
        ),
        expected,
      );
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: oldRecoveryKey.toLowerCase().replaceAll('-', ' '),
          bundle: oldBundle,
        ),
        expected,
      );
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: oldBundle,
        ),
        expected,
      );
      // ...and a one-character slip is still refused.
      expect(
        await VaultCrypto.unlockWithRecoveryKey(
          userId: user,
          recoveryKey: oldRecoveryKey.replaceFirst('MN6P', 'MN6Q'),
          bundle: oldBundle,
        ),
        isNull,
      );
    });

    test('recoveryKeyLines keeps whole groups together', () {
      expect(VaultCrypto.recoveryKeyLines('AAAA-BBBB-CCCC'), ['AAAA-BBBB-CCCC']);
      expect(
        VaultCrypto.recoveryKeyLines('AAAA-BBBB-CCCC-DDDD-EEEE'),
        ['AAAA-BBBB-CCCC-DDDD', 'EEEE'],
      );
      expect(
        VaultCrypto.recoveryKeyLines('AAAA-BBBB-CCCC', groupsPerLine: 2),
        ['AAAA-BBBB', 'CCCC'],
      );
      expect(VaultCrypto.recoveryKeyLines(''), isEmpty);
    });
  });

  group('record encryption', () {
    Future<String> enc(String text, {String id = 'r1', String kind = 'history'}) =>
        VaultCrypto.encryptRecord(
          masterKey: setup.masterKey,
          userId: user,
          profileId: 'default',
          kind: kind,
          recordId: id,
          plaintext: text,
        );

    Future<String?> dec(
      String envelope, {
      String id = 'r1',
      String kind = 'history',
      String profile = 'default',
      String uid = user,
      Uint8List? key,
    }) => VaultCrypto.decryptRecord(
      masterKey: key ?? setup.masterKey,
      userId: uid,
      profileId: profile,
      kind: kind,
      recordId: id,
      envelope: envelope,
    );

    test('round-trips unicode and never leaks plaintext', () async {
      const text = '{"url":"https://example.com/ünï","title":"日本語"}';
      final box = await enc(text);
      expect(box.contains('example.com'), isFalse);
      expect(await dec(box), text);
    });

    test('same plaintext encrypts differently each time (random nonce)', () async {
      expect(await enc('same'), isNot(await enc('same')));
    });

    test('ciphertext cannot be moved to another row, kind, profile or user', () async {
      final box = await enc('secret');
      expect(await dec(box, id: 'r2'), isNull);
      expect(await dec(box, kind: 'bookmark'), isNull);
      expect(await dec(box, profile: 'work'), isNull);
      expect(await dec(box, uid: '22222222-2222-2222-2222-222222222222'), isNull);
    });

    test('tampering and a wrong key are detected', () async {
      final box = await enc('secret');
      final parts = box.split('.');
      final flipped = parts[2].startsWith('A')
          ? 'B${parts[2].substring(1)}'
          : 'A${parts[2].substring(1)}';
      parts[2] = flipped;
      expect(await dec(parts.join('.')), isNull);
      expect(await dec(box, key: Uint8List(32)), isNull);
    });

    test('malformed envelopes return null instead of throwing', () async {
      for (final bad in ['', 'v1', 'v2.a.b.c', 'v1.!!.??.##', 'v1.AAAA.AAAA.AAAA']) {
        expect(await dec(bad), isNull, reason: bad);
      }
    });
  });

  group('passphrase policy', () {
    test('rejects short, repeated and common passphrases', () {
      expect(VaultCrypto.validatePassphrase('short'), isNotNull);
      expect(VaultCrypto.validatePassphrase('aaaaaaaaaaaaaaaa'), isNotNull);
      expect(VaultCrypto.validatePassphrase('Password1234'), isNotNull);
      expect(VaultCrypto.validatePassphrase('            x'), isNotNull);
    });

    test('accepts a long passphrase', () {
      expect(VaultCrypto.validatePassphrase('correct horse battery'), isNull);
    });
  });
}
