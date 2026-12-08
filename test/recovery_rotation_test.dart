import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/recovery_rotation.dart';
import 'package:saboor_browser/security/vault_crypto.dart';

void main() {
  const user = '11111111-1111-1111-1111-111111111111';
  const otherUser = '22222222-2222-2222-2222-222222222222';
  const pass = 'correct horse battery staple';
  const quick = KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1);

  late VaultSetup setup;

  setUpAll(() async {
    setup = await VaultCrypto.createVault(
      userId: user,
      passphrase: pass,
      params: quick,
    );
  });

  Future<Uint8List?> byRecovery(String key, KeyBundle b, {String uid = user}) =>
      VaultCrypto.unlockWithRecoveryKey(userId: uid, recoveryKey: key, bundle: b);

  group('createRecoveryRotation', () {
    test('makes a new 256-bit key and changes nothing stored', () async {
      final before = setup.bundle.recoveryWrappedMasterKey;
      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: setup.masterKey,
        current: setup.bundle,
      );
      expect(rot.recoveryKey.split('-'), hasLength(13));
      expect(rot.recoveryKey, isNot(setup.recoveryKey));
      expect(rot.wrappedMasterKey, isNot(before));
      expect(rot.previousWrappedMasterKey, before);

      // Nothing was installed: the old key still works, the new one does not.
      expect(setup.bundle.recoveryWrappedMasterKey, before);
      expect(await byRecovery(setup.recoveryKey, setup.bundle), setup.masterKey);
      expect(await byRecovery(rot.recoveryKey, setup.bundle), isNull);
    });

    test('once installed the new key works and the old one stops', () async {
      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: setup.masterKey,
        current: setup.bundle,
      );
      final next = setup.bundle.copyWithRecovery(rot.wrappedMasterKey);
      expect(await byRecovery(rot.recoveryKey, next), setup.masterKey);
      expect(await byRecovery(setup.recoveryKey, next), isNull);
    });

    test('the passphrase wrapping is untouched', () async {
      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: setup.masterKey,
        current: setup.bundle,
      );
      final next = setup.bundle.copyWithRecovery(rot.wrappedMasterKey);
      expect(next.kdfSalt, setup.bundle.kdfSalt);
      expect(next.wrappedMasterKey, setup.bundle.wrappedMasterKey);
      expect(next.params, same(setup.bundle.params));
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: next,
        ),
        setup.masterKey,
      );
    });

    test('the new key is bound to the user', () async {
      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: setup.masterKey,
        current: setup.bundle,
      );
      final next = setup.bundle.copyWithRecovery(rot.wrappedMasterKey);
      expect(await byRecovery(rot.recoveryKey, next, uid: otherUser), isNull);
    });

    test('every call makes a different key', () async {
      final keys = <String>{};
      for (var i = 0; i < 5; i++) {
        keys.add(
          (await VaultCrypto.createRecoveryRotation(
            userId: user,
            masterKey: setup.masterKey,
            current: setup.bundle,
          )).recoveryKey,
        );
      }
      expect(keys, hasLength(5));
    });

    test('a vault with no recovery copy at all can get one', () async {
      final none = KeyBundle(
        kdfSalt: setup.bundle.kdfSalt,
        params: setup.bundle.params,
        wrappedMasterKey: setup.bundle.wrappedMasterKey,
      );
      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: setup.masterKey,
        current: none,
      );
      expect(rot.previousWrappedMasterKey, isNull);
      final next = none.copyWithRecovery(rot.wrappedMasterKey);
      expect(await byRecovery(rot.recoveryKey, next), setup.masterKey);
    });

    test('replaces a 160-bit key from a vault made before the change', () async {
      // Golden vault made by the previous version (160-bit recovery key);
      // synthetic user and passphrase.
      const old = KeyBundle(
        kdfSalt: 'pD-b6uFZN9yNSTNZLcoxPg',
        params: quick,
        wrappedMasterKey:
            'v1.I5nW07GH_o8Byr8A.w09kaw2A4lnK7BJI83ZYhrAmtuf9uI85Khb1B6FTeG4.sSKL0hUqonZ_rJDQG7_1tQ',
        recoveryWrappedMasterKey:
            'v1.FNvmF8XX2XzjlJbb.TbS2Rh9QrNciA3TTlsinyojq0bb98I3ECB6tj0s6J-k.KC3iN1MQNJMluBPP-cZvNA',
      );
      const oldKey = 'MN6P-GQQ7-HPVK-34CG-C7G3-S0H6-1G13-XGR4';
      const hex =
          '165f23857a72b790de59bef96a6be87ce99c2468a7df0e498316c5cb093fc6a6';
      final mk = Uint8List.fromList([
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ]);
      expect(await byRecovery(oldKey, old), mk, reason: 'fixture sanity');

      final rot = await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: mk,
        current: old,
      );
      final next = old.copyWithRecovery(rot.wrappedMasterKey);
      expect(rot.recoveryKey.split('-'), hasLength(13));
      expect(await byRecovery(rot.recoveryKey, next), mk);
      expect(await byRecovery(oldKey, next), isNull);
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: next,
        ),
        mk,
      );
    });

    test('rejects a master key of the wrong size', () async {
      for (final size in [0, 16, 31, 33]) {
        await expectLater(
          VaultCrypto.createRecoveryRotation(
            userId: user,
            masterKey: Uint8List(size),
            current: setup.bundle,
          ),
          throwsArgumentError,
          reason: '$size bytes',
        );
      }
    });

    test('a key wiped right after the call is still the key that gets wrapped', () async {
      // Sign-out zeroes the live key while this runs.
      final live = Uint8List.fromList(setup.masterKey);
      final pending = VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: live,
        current: setup.bundle,
      );
      live.fillRange(0, live.length, 0);
      final rot = await pending;
      final next = setup.bundle.copyWithRecovery(rot.wrappedMasterKey);
      expect(await byRecovery(rot.recoveryKey, next), setup.masterKey);
    });

    test('leaves the caller\'s key intact', () async {
      final key = Uint8List.fromList(setup.masterKey);
      await VaultCrypto.createRecoveryRotation(
        userId: user,
        masterKey: key,
        current: setup.bundle,
      );
      expect(key, setup.masterKey);
    });
  });

  group('PendingRecoveryKey', () {
    Future<PendingRecoveryKey> prepare(PersistRecoveryWrap persist) async {
      final p = await PendingRecoveryKey.prepare(
        userId: user,
        masterKey: setup.masterKey,
        current: setup.bundle,
        persist: persist,
      );
      return p!;
    }

    test('writes nothing until it is committed', () async {
      var calls = 0;
      final p = await prepare((_, _) async {
        calls++;
        return true;
      });
      expect(calls, 0);
      expect(p.isStored, isFalse);
      expect(p.recoveryKey.split('-'), hasLength(13));
    });

    test('commit stores once, passing the old copy to check against', () async {
      final seen = <(String, String?)>[];
      final p = await prepare((n, prev) async {
        seen.add((n, prev));
        return true;
      });
      expect(await p.commit(), RecoveryCommit.stored);
      expect(p.isStored, isTrue);
      expect(seen, hasLength(1));
      expect(seen.single.$2, setup.bundle.recoveryWrappedMasterKey);

      // What was stored is what the shown key opens.
      final next = setup.bundle.copyWithRecovery(seen.single.$1);
      expect(await byRecovery(p.recoveryKey, next), setup.masterKey);
    });

    test('committing again after success does not write again', () async {
      var calls = 0;
      final p = await prepare((_, _) async {
        calls++;
        return true;
      });
      await p.commit();
      expect(await p.commit(), RecoveryCommit.stored);
      expect(calls, 1);
    });

    test('a copy changed elsewhere is reported and nothing is written', () async {
      var calls = 0;
      final p = await prepare((_, _) async {
        calls++;
        return false;
      });
      expect(await p.commit(), RecoveryCommit.changedElsewhere);
      expect(p.isStored, isFalse);
      // Final: repeating it does not try to overwrite the other change.
      expect(await p.commit(), RecoveryCommit.changedElsewhere);
      expect(calls, 1);
    });

    test('a failed save leaves the old key valid and can be retried', () async {
      var calls = 0;
      final p = await prepare((_, _) async {
        calls++;
        if (calls == 1) throw StateError('offline');
        return true;
      });
      expect(await p.commit(), RecoveryCommit.failed);
      expect(p.isStored, isFalse);
      expect(await p.commit(), RecoveryCommit.stored);
      expect(calls, 2);
    });

    test('two commits at once make one save', () async {
      var calls = 0;
      final p = await prepare((_, _) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return true;
      });
      final results = await Future.wait([p.commit(), p.commit(), p.commit()]);
      expect(results, everyElement(RecoveryCommit.stored));
      expect(calls, 1);
    });

    test('prepare gives null instead of throwing when it cannot make a key', () async {
      final p = await PendingRecoveryKey.prepare(
        userId: user,
        masterKey: Uint8List(16),
        current: setup.bundle,
        persist: (_, _) async => true,
      );
      expect(p, isNull);
    });
  });
}
