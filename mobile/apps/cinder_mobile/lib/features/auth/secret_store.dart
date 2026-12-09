import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The only data the app writes to the phone for account features, and it is
/// OS-protected (Android Keystore / iOS Keychain):
///
///  * the Supabase session (refresh token), so you stay signed in, and
///  * the unlocked vault key, so the sync passphrase is not asked every launch.
///
/// Everything else (history, bookmarks, tabs, settings) lives in memory and in
/// the encrypted cloud store.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Android Keystore / iOS Keychain. Items stay on this device (never iCloud).
class KeystoreSecretStore implements SecretStore {
  KeystoreSecretStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory store for tests and for builds without account support.
class MemorySecretStore implements SecretStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

/// Keeps the Supabase session in the secret store instead of the default
/// plaintext preferences file.
class SecureSupabaseStorage extends LocalStorage {
  SecureSupabaseStorage(this._store, {String profileId = 'default'})
      : _key = 'cinder.supabase.session.$profileId';

  final SecretStore _store;
  final String _key;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => (await _store.read(_key)) != null;

  @override
  Future<String?> accessToken() => _store.read(_key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _store.write(_key, persistSessionString);

  @override
  Future<void> removePersistedSession() => _store.delete(_key);
}

/// Caches the unwrapped vault key per user in the secret store.
class MasterKeyCache {
  MasterKeyCache(this._store);

  final SecretStore _store;

  String _key(String userId) => 'cinder.vault.mk.$userId';

  Future<Uint8List?> load(String userId) async {
    final raw = await _store.read(_key(userId));
    if (raw == null) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String userId, Uint8List masterKey) =>
      _store.write(_key(userId), base64Encode(masterKey));

  Future<void> clear(String userId) => _store.delete(_key(userId));
}
