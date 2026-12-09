import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import 'secret_store.dart';

/// How the unlocked vault key is protected on this phone.
@immutable
class SecuritySettings {
  const SecuritySettings({
    this.rememberKey = true,
    this.requireDeviceLock = true,
    this.autoLockMinutes = 5,
  });

  /// Keep the unlocked key in Keystore / Keychain so the sync passphrase is not
  /// asked on every launch. Off = "ask every launch": nothing is kept.
  final bool rememberKey;

  /// Reading the kept key needs your fingerprint, face or screen lock.
  final bool requireDeviceLock;

  /// Lock again after the app has been in the background this long.
  /// 0 = as soon as you leave; -1 = never.
  final int autoLockMinutes;

  static const List<int> autoLockChoices = [0, 1, 5, 15, -1];

  SecuritySettings copyWith({
    bool? rememberKey,
    bool? requireDeviceLock,
    int? autoLockMinutes,
  }) =>
      SecuritySettings(
        rememberKey: rememberKey ?? this.rememberKey,
        requireDeviceLock: requireDeviceLock ?? this.requireDeviceLock,
        autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      );

  String encode() => jsonEncode({
        'rememberKey': rememberKey,
        'requireDeviceLock': requireDeviceLock,
        'autoLockMinutes': autoLockMinutes,
      });

  /// Unreadable or tampered values fall back to the safe defaults.
  static SecuritySettings decode(String? raw) {
    if (raw == null) return const SecuritySettings();
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const SecuritySettings();
      final minutes = m['autoLockMinutes'];
      return SecuritySettings(
        rememberKey: m['rememberKey'] is bool ? m['rememberKey'] as bool : true,
        requireDeviceLock:
            m['requireDeviceLock'] is bool ? m['requireDeviceLock'] as bool : true,
        autoLockMinutes:
            minutes is int && autoLockChoices.contains(minutes) ? minutes : 5,
      );
    } catch (_) {
      return const SecuritySettings();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SecuritySettings &&
      other.rememberKey == rememberKey &&
      other.requireDeviceLock == requireDeviceLock &&
      other.autoLockMinutes == autoLockMinutes;

  @override
  int get hashCode => Object.hash(rememberKey, requireDeviceLock, autoLockMinutes);
}

class SecuritySettingsStore {
  SecuritySettingsStore(this._store);

  final SecretStore _store;
  static const _key = 'cinder.security.settings';

  Future<SecuritySettings> load() async =>
      SecuritySettings.decode(await _store.read(_key));

  Future<void> save(SecuritySettings s) => _store.write(_key, s.encode());
}

/// Asks the phone to confirm it is really you (fingerprint, face, PIN, pattern).
abstract class DeviceAuthenticator {
  /// True when the phone has a screen lock or biometrics set up.
  Future<bool> isSupported();

  /// True only if the person passed the check. Cancel, failure and errors all
  /// return false, so callers can never be unlocked by a failure.
  Future<bool> authenticate(String reason);
}

class LocalDeviceAuthenticator implements DeviceAuthenticator {
  LocalDeviceAuthenticator([LocalAuthentication? auth])
      : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// Scriptable stand-in for tests and for builds without a device lock.
class FakeDeviceAuthenticator implements DeviceAuthenticator {
  FakeDeviceAuthenticator({this.supported = true, this.approve = true});

  bool supported;
  bool approve;
  int prompts = 0;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    return supported && approve;
  }
}
