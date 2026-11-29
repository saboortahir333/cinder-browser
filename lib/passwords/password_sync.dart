import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';
import 'package:saboor_browser/services/cloud_store.dart';

/// Mirrors the local [PasswordVault] to the end-to-end encrypted cloud store.
///
/// What the server sees: opaque record ids (random, unrelated to the site),
/// ciphertext sealed with AES-256-GCM under a key derived from the user's
/// vault master key *for the `password` kind only*, with the record's identity
/// bound as associated data (see `VaultCrypto`). Sites, user names, passwords
/// and notes are all inside the ciphertext. The server also sees how many
/// records there are, their sizes and when they change (documented residual).
///
/// Merge rule: per record, the newest `updatedAt` wins; deletions travel as
/// tombstones. Sync never runs for guests, for a locked vault, or in private
/// windows (there is no [PasswordSync] there at all).
class PasswordSync {
  PasswordSync({
    required this.vault,
    required this.cloud,
    required this.keys,
    this.debounce = const Duration(seconds: 2),
    this.resyncEvery = const Duration(minutes: 5),
  });

  static const String kind = 'password';
  static const int fetchLimit = 2500;

  final PasswordVault vault;
  final CloudStore cloud;
  final VaultKeySource keys;
  final Duration debounce;
  final Duration resyncEvery;

  Timer? _debounceTimer;
  Timer? _periodic;
  bool _running = false;
  bool _again = false;
  bool _attached = false;
  bool _disposed = false;
  int _failures = 0;

  /// Start reacting to local changes and re-reading the cloud now and then.
  void attach() {
    if (_attached) return;
    _attached = true;
    vault.addListener(_onVaultChanged);
    _periodic = Timer.periodic(resyncEvery, (_) => unawaited(syncNow()));
  }

  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _periodic?.cancel();
    if (_attached) vault.removeListener(_onVaultChanged);
  }

  bool get canSync => cloud.isSyncing && keys.userId != null;

  void _onVaultChanged() {
    // Changes made by a sync run itself never trigger another run.
    if (_running || !canSync || _disposed) return;
    if (vault.dirtyIds.isEmpty) return; // nothing to upload
    _schedule(debounce);
  }

  void _schedule(Duration after) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(after, () => unawaited(syncNow()));
  }

  /// Signing out: push what has not been uploaded, while the key still exists.
  Future<void> pushBeforeSignOut() async {
    _debounceTimer?.cancel();
    await syncNow();
  }

  /// The user signed out on purpose: synced records leave the device.
  void onSignedOut() {
    _debounceTimer?.cancel();
    vault.releaseOwner();
  }

  /// Reads the cloud copy, merges it, and uploads whatever is newer here.
  Future<void> syncNow() async {
    if (_disposed || !canSync) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _syncOnce();
      } while (_again && !_disposed);
    } catch (error) {
      // Never include record content in a log line.
      debugPrint('PasswordSync failed: ${error.runtimeType}');
    } finally {
      _running = false;
    }
  }

  Future<void> _syncOnce() async {
    final uid = keys.userId;
    if (uid == null || !cloud.isSyncing) return;
    if (vault.owner != uid) {
      // Records of a previous account never move into this account's cloud;
      // records made as a guest (no owner) join it.
      if (vault.owner != null) vault.releaseOwner();
      vault.adoptOwner(uid);
    }
    await cloud.load(kind, limit: fetchLimit);
    if (!canSync) return; // signed out / locked while we waited

    final remote = <VaultEntry>[];
    for (final value in cloud.values(kind)) {
      final id = value['i'];
      if (id is! String) continue;
      final entry = VaultEntry.tryFromJson(id, value);
      if (entry != null) remote.add(entry);
    }
    final toPush = vault.mergeRemote(remote);
    final pushed = <String>[];
    for (final entry in toPush) {
      final json = <String, dynamic>{...entry.toJson(), 'i': entry.id};
      if (cloud.put(kind, entry.id, json)) pushed.add(entry.id);
    }
    for (final id in vault.purgeTombstones()) {
      cloud.remove(kind, id);
    }
    // Confirm the upload before calling the records "synced" (the store
    // retries in the background, but only a finished flush proves delivery).
    for (var i = 0; i < 4 && cloud.pendingCountFor(kind) > 0; i++) {
      await cloud.flush();
      if (cloud.pendingCountFor(kind) > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    if (cloud.pendingCountFor(kind) == 0) {
      _failures = 0;
      vault.markSynced([...pushed, ...remote.map((e) => e.id)]);
    } else {
      // Offline or the server refused: try again later, a little slower each
      // time, so a dead network is not hammered.
      _failures++;
      final seconds = (5 << (_failures > 6 ? 6 : _failures)).clamp(5, 300);
      _schedule(Duration(seconds: seconds));
    }
    await vault.flush();
  }
}
