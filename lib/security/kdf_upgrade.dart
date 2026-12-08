import 'dart:typed_data';

import 'package:saboor_browser/security/vault_crypto.dart';

/// Stores [next] in place of [previous]. Returns `true` only when the stored
/// copy was really replaced; `false` when [previous] was no longer the stored
/// one (changed from another device in the meantime) and nothing was written.
typedef PersistKeyBundle =
    Future<bool> Function(KeyBundle next, KeyBundle previous);

/// Moves a vault that was created with weaker Argon2id settings to the current
/// default right after its passphrase was accepted.
///
/// Never throws and never changes anything unless every step worked, so the
/// worst outcome is that the vault stays as it was and is tried again at the
/// next unlock. Returns the bundle that is now stored, or `null` when nothing
/// was changed.
///
/// [masterKey] is copied first and the copy is wiped at the end. The caller's
/// key can be wiped at any moment (sign-out while the slow derivation runs);
/// re-wrapping an already zeroed key would silently lock the user out of their
/// own data.
Future<KeyBundle?> upgradeStoredKdf({
  required String userId,
  required String passphrase,
  required Uint8List masterKey,
  required KeyBundle current,
  required PersistKeyBundle persist,
}) async {
  if (!VaultCrypto.needsKdfUpgrade(current.params)) return null;
  final copy = Uint8List.fromList(masterKey);
  try {
    final next = await VaultCrypto.upgradeKdf(
      userId: userId,
      passphrase: passphrase,
      masterKey: copy,
      current: current,
    );
    if (next == null) return null;
    return await persist(next, current) ? next : null;
  } catch (_) {
    return null;
  } finally {
    copy.fillRange(0, copy.length, 0);
  }
}
