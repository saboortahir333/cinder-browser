import 'dart:async';

import '../auth/secret_store.dart';

/// Remembers that the welcome animation has been shown.
///
/// The one flag goes into the Keystore-backed [SecretStore] (the app keeps
/// nothing else on the phone). If the store fails or is slow, the welcome is
/// treated as already seen, so a broken Keystore can never block the browser.
class WelcomeStore {
  WelcomeStore(this._store);

  final SecretStore _store;

  static const String key = 'cinder.welcome.v1';

  /// True when the welcome was shown before, or when that cannot be told.
  Future<bool> hasSeen() async {
    try {
      final value =
          await _store.read(key).timeout(const Duration(seconds: 2));
      return value != null;
    } catch (_) {
      return true;
    }
  }

  Future<void> markSeen() async {
    try {
      await _store.write(key, '1').timeout(const Duration(seconds: 2));
    } catch (_) {
      // Not being able to save the flag only means the welcome may play again.
    }
  }
}
