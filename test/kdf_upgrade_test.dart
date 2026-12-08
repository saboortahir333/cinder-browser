import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/kdf_upgrade.dart';
import 'package:saboor_browser/security/vault_crypto.dart';

void main() {
  const user = '11111111-1111-1111-1111-111111111111';
  const pass = 'correct horse battery staple';
  const legacy = KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1);

  late VaultSetup old;
  late VaultSetup fresh;

  setUpAll(() async {
    old = await VaultCrypto.createVault(
      userId: user,
      passphrase: pass,
      params: legacy,
    );
    fresh = await VaultCrypto.createVault(userId: user, passphrase: pass);
  });

  group('upgradeStoredKdf', () {
    test('upgrades an old vault, saves it once and returns what was saved', () async {
      final saved = <KeyBundle>[];
      KeyBundle? previousSeen;
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
        persist: (next, previous) async {
          saved.add(next);
          previousSeen = previous;
          return true;
        },
      );

      expect(saved, hasLength(1));
      expect(result, same(saved.single));
      expect(previousSeen, same(old.bundle));
      expect(result!.params.memoryKib, VaultCrypto.defaultKdf.memoryKib);
      expect(result.params.iterations, VaultCrypto.defaultKdf.iterations);
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: result,
        ),
        old.masterKey,
      );
    });

    test('does nothing at all when the vault is already strong', () async {
      var calls = 0;
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: fresh.masterKey,
        current: fresh.bundle,
        persist: (_, _) async {
          calls++;
          return true;
        },
      );
      expect(result, isNull);
      expect(calls, 0);
    });

    test('reports nothing changed when the stored copy was replaced elsewhere', () async {
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
        persist: (_, _) async => false,
      );
      expect(result, isNull);
    });

    test('a failing save is swallowed and reports nothing changed', () async {
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: old.bundle,
        persist: (_, _) async => throw StateError('offline'),
      );
      expect(result, isNull);
    });

    test('bad settings are swallowed and nothing is saved', () async {
      var calls = 0;
      final hostile = KeyBundle(
        kdfSalt: old.bundle.kdfSalt,
        params: const KdfParams(
          memoryKib: 8 * 1024 * 1024,
          iterations: 2,
          parallelism: 1,
        ),
        wrappedMasterKey: old.bundle.wrappedMasterKey,
      );
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: old.masterKey,
        current: hostile,
        persist: (_, _) async {
          calls++;
          return true;
        },
      );
      expect(result, isNull);
      expect(calls, 0);
    });

    test('a key of the wrong size is swallowed and nothing is saved', () async {
      var calls = 0;
      final result = await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: Uint8List(16),
        current: old.bundle,
        persist: (_, _) async {
          calls++;
          return true;
        },
      );
      expect(result, isNull);
      expect(calls, 0);
    });

    test('leaves the caller\'s key intact', () async {
      final key = Uint8List.fromList(old.masterKey);
      await upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: key,
        current: old.bundle,
        persist: (_, _) async => true,
      );
      expect(key, old.masterKey);
    });

    test('a sign-out that wipes the key mid-way cannot lock the user out', () async {
      // Sign-out zeroes the live key while the slow derivation is running.
      // The upgrade must still wrap the real key, not the zeroed one.
      final live = Uint8List.fromList(old.masterKey);
      final expected = Uint8List.fromList(old.masterKey);
      KeyBundle? saved;

      final pending = upgradeStoredKdf(
        userId: user,
        passphrase: pass,
        masterKey: live,
        current: old.bundle,
        persist: (next, _) async {
          saved = next;
          return true;
        },
      );
      live.fillRange(0, live.length, 0); // the wipe, right after the call

      final result = await pending;
      expect(result, isNotNull);
      expect(saved, isNotNull);
      expect(
        await VaultCrypto.unlockWithPassphrase(
          userId: user,
          passphrase: pass,
          bundle: saved!,
        ),
        expected,
      );
    });
  });
}
