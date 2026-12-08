import 'dart:typed_data';

import 'package:saboor_browser/security/vault_crypto.dart';

/// Stores [newWrapped] as the vault's recovery copy, but only if the stored one
/// is still [previousWrapped] (`null` meaning "none yet"). Returns `true` when
/// it was replaced, `false` when it had been changed meanwhile and nothing was
/// written. May throw (offline, server error).
typedef PersistRecoveryWrap =
    Future<bool> Function(String newWrapped, String? previousWrapped);

enum RecoveryCommit {
  /// The new key is now the one that works.
  stored,

  /// The stored recovery copy changed since the new key was made (another
  /// device replaced it). Nothing was written; start over.
  changedElsewhere,

  /// Could not be saved (offline or a server error). The old key still works;
  /// it is safe to try again.
  failed,
}

/// A new recovery key that is made first and takes effect only on [commit].
///
/// The order matters. Replacing the stored copy makes the *old* key stop
/// working, so the new key has to be on screen, and the user has to confirm
/// they saved it, before anything is written. If they close the dialog
/// instead, nothing has changed and the old key is still valid. Compare vault
/// creation, where the key is shown after the vault already exists.
class PendingRecoveryKey {
  PendingRecoveryKey._(this._rotation, this._persist);

  final RecoveryRotation _rotation;
  final PersistRecoveryWrap _persist;

  RecoveryCommit? _final;
  Future<RecoveryCommit>? _inFlight;

  /// Show to the user exactly once; never persist or log it.
  String get recoveryKey => _rotation.recoveryKey;

  /// Whether [commit] has stored it.
  bool get isStored => _final == RecoveryCommit.stored;

  /// Makes a new recovery key under [masterKey] without changing anything.
  /// Returns `null` if it could not be made (never throws).
  static Future<PendingRecoveryKey?> prepare({
    required String userId,
    required Uint8List masterKey,
    required KeyBundle current,
    required PersistRecoveryWrap persist,
  }) async {
    try {
      final rotation = await VaultCrypto.createRecoveryRotation(
        userId: userId,
        masterKey: masterKey,
        current: current,
      );
      return PendingRecoveryKey._(rotation, persist);
    } catch (_) {
      return null;
    }
  }

  /// Stores the new key. Never throws. Calling it again after [stored] or
  /// [changedElsewhere] repeats that result without writing again, calling it
  /// while a save is running joins that save, and a [failed] one can be tried
  /// again.
  Future<RecoveryCommit> commit() {
    final done = _final;
    if (done != null) return Future.value(done);
    return _inFlight ??= _save();
  }

  Future<RecoveryCommit> _save() async {
    RecoveryCommit result;
    try {
      final replaced = await _persist(
        _rotation.wrappedMasterKey,
        _rotation.previousWrappedMasterKey,
      );
      result = replaced
          ? RecoveryCommit.stored
          : RecoveryCommit.changedElsewhere;
    } catch (_) {
      result = RecoveryCommit.failed;
    }
    if (result != RecoveryCommit.failed) _final = result;
    _inFlight = null;
    return result;
  }
}
