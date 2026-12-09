// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:typed_data';

import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/widgets.dart';

import 'account_backend.dart';
import 'device_security.dart';
import 'secret_store.dart';

enum AccountState {
  /// Not signed in. The browser works, but nothing is saved anywhere.
  guest,

  /// Signed in, no vault yet: a sync passphrase must be created.
  needsVaultSetup,

  /// Signed in, vault exists, key not available on this phone.
  locked,

  /// Signed in and the key is in memory: encrypted sync can run.
  unlocked,
}

class AccountResult {
  const AccountResult.ok({this.message, this.recoveryKey}) : ok = true;
  const AccountResult.fail(this.message) : ok = false, recoveryKey = null;

  final bool ok;
  final String? message;

  /// Present only right after vault creation: show once, then discard.
  final String? recoveryKey;
}

/// Sign-in state and the in-memory vault key. Mirrors the desktop service so
/// both apps open the same vault.
class AccountService extends ChangeNotifier {
  AccountService({
    required AccountBackend? backend,
    required SecretStore secrets,
    KdfParams kdfParams = VaultCrypto.defaultKdf,
    bool upgradeWeakKdf = true,
    DeviceAuthenticator? authenticator,
    DateTime Function()? clock,
  })  : _backend = backend,
        _cache = MasterKeyCache(secrets),
        _settingsStore = SecuritySettingsStore(secrets),
        _authenticator = authenticator ?? FakeDeviceAuthenticator(supported: false),
        _now = clock ?? DateTime.now,
        _kdfParams = kdfParams,
        _upgradeWeakKdf = upgradeWeakKdf;

  final AccountBackend? _backend;
  final MasterKeyCache _cache;
  final SecuritySettingsStore _settingsStore;
  final DeviceAuthenticator _authenticator;
  final DateTime Function() _now;
  final KdfParams _kdfParams;
  final bool _upgradeWeakKdf;

  SecuritySettings _settings = const SecuritySettings();
  bool _securityLoaded = false;
  bool _deviceLockSupported = false;
  bool _hasCachedKey = false;
  DateTime? _backgroundedAt;

  AccountState _state = AccountState.guest;
  Uint8List? _masterKey;
  KeyBundle? _bundle;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;

  /// False in a build with no server configured: the browser works, sync is off.
  bool get isAvailable => _backend != null;

  AccountState get state => _state;
  String? get userId => _backend?.userId;
  String? get email => _backend?.email;

  /// The key for encrypting synced records; null unless [state] is unlocked.
  Uint8List? get masterKey => _masterKey;

  SecuritySettings get settings => _settings;

  /// Whether this phone has a screen lock / biometrics the app can ask for.
  bool get deviceLockSupported => _deviceLockSupported;

  bool get _enforceDeviceLock =>
      _settings.rememberKey && _settings.requireDeviceLock && _deviceLockSupported;

  /// Locked, but the kept key can be released by a fingerprint / face / PIN.
  bool get canUnlockWithDevice =>
      _state == AccountState.locked && _hasCachedKey && _enforceDeviceLock;

  /// Call once at startup, after the backend is ready.
  Future<void> restore() async {
    final uid = userId;
    if (uid == null) {
      _setState(AccountState.guest);
      return;
    }
    await _resolveVaultState(uid);
  }

  Future<AccountResult> signUp(String email, String password) async {
    final backend = _backend;
    if (backend == null) return _unavailable;
    final cleaned = email.trim();
    final problem = validateCredentials(cleaned, password);
    if (problem != null) return AccountResult.fail(problem);
    final outcome = await backend.signUp(cleaned, password);
    if (!outcome.ok) return AccountResult.fail(outcome.message);
    if (outcome.needsEmailConfirmation) {
      return const AccountResult.ok(
        message: 'Check your inbox to confirm your e-mail address, then sign in.',
      );
    }
    final uid = userId;
    if (uid != null) await _resolveVaultState(uid);
    return const AccountResult.ok();
  }

  Future<AccountResult> signIn(String email, String password) async {
    final backend = _backend;
    if (backend == null) return _unavailable;
    if (_isThrottled) return _tooMany;
    final cleaned = email.trim();
    if (cleaned.isEmpty || password.isEmpty) {
      return const AccountResult.fail('Enter your e-mail and password.');
    }
    final outcome = await backend.signIn(cleaned, password);
    if (!outcome.ok) {
      _registerFailure();
      return AccountResult.fail(outcome.message);
    }
    _failedAttempts = 0;
    final uid = userId;
    if (uid == null) return const AccountResult.fail('Sign-in failed.');
    await _resolveVaultState(uid);
    return const AccountResult.ok();
  }

  /// Signs out and wipes every secret held for this user on this phone.
  Future<void> signOut() async {
    final uid = userId;
    _wipeKey();
    _bundle = null;
    _hasCachedKey = false;
    if (uid != null) await _cache.clear(uid);
    await _backend?.signOut();
    _setState(AccountState.guest);
  }

  /// First-time vault creation. Returns the recovery key to show once.
  Future<AccountResult> createVault(String passphrase) async {
    final backend = _backend;
    final uid = userId;
    if (backend == null || uid == null || _state != AccountState.needsVaultSetup) {
      return const AccountResult.fail('Sign in first.');
    }
    final problem = VaultCrypto.validatePassphrase(
      passphrase,
      personal: _personalHints(),
    );
    if (problem != null) return AccountResult.fail(problem);
    try {
      final setup = await VaultCrypto.createVault(
        userId: uid,
        passphrase: passphrase,
        params: _kdfParams,
      );
      await backend.insertKeyRow(setup.bundle.toRow());
      _bundle = setup.bundle;
      await _adoptKey(uid, setup.masterKey);
      return AccountResult.ok(recoveryKey: setup.recoveryKey);
    } catch (_) {
      return const AccountResult.fail('Could not create your vault.');
    }
  }

  Future<AccountResult> unlock(String passphrase) async {
    final uid = userId;
    final bundle = _bundle;
    if (uid == null || bundle == null || _state != AccountState.locked) {
      return const AccountResult.fail('Nothing to unlock.');
    }
    if (_isThrottled) return _tooMany;
    final key = await VaultCrypto.unlockWithPassphrase(
      userId: uid,
      passphrase: passphrase,
      bundle: bundle,
    );
    if (key == null) {
      _registerFailure();
      return const AccountResult.fail('Incorrect sync passphrase.');
    }
    _failedAttempts = 0;
    await _adoptKey(uid, key);
    // A vault made with older, weaker Argon2id settings is moved to the current
    // ones now that the passphrase is in hand. Best effort and in the
    // background: the user is already unlocked and never waits for it.
    if (_upgradeWeakKdf && VaultCrypto.needsKdfUpgrade(bundle.params)) {
      unawaited(
        upgradeStoredKdf(
          userId: uid,
          passphrase: passphrase,
          masterKey: key,
          current: bundle,
          persist: (next, previous) => _persistUpgradedBundle(uid, next, previous),
        ),
      );
    }
    return const AccountResult.ok();
  }

  Future<AccountResult> unlockWithRecoveryKey(String recoveryKey) async {
    final uid = userId;
    final bundle = _bundle;
    if (uid == null || bundle == null || _state != AccountState.locked) {
      return const AccountResult.fail('Nothing to unlock.');
    }
    if (_isThrottled) return _tooMany;
    final key = await VaultCrypto.unlockWithRecoveryKey(
      userId: uid,
      recoveryKey: recoveryKey,
      bundle: bundle,
    );
    if (key == null) {
      _registerFailure();
      return const AccountResult.fail('That recovery key is not valid.');
    }
    _failedAttempts = 0;
    await _adoptKey(uid, key);
    return const AccountResult.ok();
  }

  /// Releases the kept key after the phone confirms it is really you.
  Future<AccountResult> unlockWithDevice() async {
    final uid = userId;
    if (uid == null || !canUnlockWithDevice) {
      return const AccountResult.fail('Enter your sync passphrase.');
    }
    final ok = await _authenticator.authenticate('Unlock your Cinder sync data');
    if (!ok) return const AccountResult.fail('Device unlock was cancelled.');
    final key = await _cache.load(uid);
    if (key == null) {
      _hasCachedKey = false;
      notifyListeners();
      return const AccountResult.fail('Enter your sync passphrase.');
    }
    _masterKey = key;
    _setState(AccountState.unlocked);
    return const AccountResult.ok();
  }

  /// Drops the key from memory. Only when the kept key is behind the device
  /// lock; otherwise re-opening would need nothing and locking means nothing.
  bool lock() {
    if (_state != AccountState.unlocked || !_hasCachedKey || !_enforceDeviceLock) {
      return false;
    }
    _wipeKey();
    _setState(AccountState.locked);
    return true;
  }

  /// Feed this app lifecycle changes so the key is dropped after time away.
  void onLifecycle(AppLifecycleState next) {
    final minutes = _settings.autoLockMinutes;
    if (next == AppLifecycleState.paused || next == AppLifecycleState.hidden) {
      _backgroundedAt ??= _now();
      if (minutes == 0) lock();
    } else if (next == AppLifecycleState.resumed) {
      final left = _backgroundedAt;
      _backgroundedAt = null;
      if (left != null &&
          minutes >= 0 &&
          _now().difference(left) >= Duration(minutes: minutes)) {
        lock();
      }
    }
  }

  /// Applies new security settings. Changing the device lock itself needs the
  /// phone's own confirmation, so a borrowed unlocked phone cannot weaken it.
  Future<AccountResult> updateSettings(SecuritySettings next) async {
    await _ensureSecurityLoaded();
    if (next == _settings) return const AccountResult.ok();
    final lockChange = next.requireDeviceLock != _settings.requireDeviceLock;
    if (lockChange && next.requireDeviceLock && !_deviceLockSupported) {
      return const AccountResult.fail(
        'Set up a screen lock or fingerprint on this phone first.',
      );
    }
    if (lockChange && _deviceLockSupported) {
      final ok = await _authenticator.authenticate('Confirm to change sync security');
      if (!ok) return const AccountResult.fail('Change cancelled.');
    }
    _settings = next;
    await _settingsStore.save(next);
    final uid = userId;
    if (uid != null) {
      if (!next.rememberKey) {
        await _cache.clear(uid);
        _hasCachedKey = false;
      } else if (_state == AccountState.unlocked && _masterKey != null) {
        await _cache.save(uid, _masterKey!);
        _hasCachedKey = true;
      }
    }
    notifyListeners();
    return const AccountResult.ok();
  }

  /// Drops a key that failed to decrypt the user's own data and asks for the
  /// passphrase again (for example if the vault was recreated elsewhere).
  Future<void> invalidateKey() async {
    final uid = userId;
    _wipeKey();
    _hasCachedKey = false;
    if (uid != null) await _cache.clear(uid);
    if (_state == AccountState.unlocked) _setState(AccountState.locked);
  }

  // -- internals ------------------------------------------------------------

  static const AccountResult _unavailable =
      AccountResult.fail('Sync is not set up in this build.');
  static const AccountResult _tooMany =
      AccountResult.fail('Too many attempts. Please wait a minute and try again.');

  bool get _isThrottled =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  Future<bool> _persistUpgradedBundle(
    String uid,
    KeyBundle next,
    KeyBundle previous,
  ) async {
    final backend = _backend;
    if (backend == null) return false;
    final replaced = await backend.replaceKeyRow(
      userId: uid,
      previousWrappedKey: previous.wrappedMasterKey,
      row: next.toRow(),
    );
    if (!replaced) return false;
    // Keep the in-memory copy in step so a later lock/unlock uses the new salt.
    if (userId == uid && _bundle?.wrappedMasterKey == previous.wrappedMasterKey) {
      _bundle = next;
    }
    return true;
  }

  /// Words from the e-mail address a passphrase must not contain.
  List<String> _personalHints() {
    final address = email;
    if (address == null || address.isEmpty) return const [];
    final local = address.split('@').first.toLowerCase();
    return [
      local,
      ...local.split(RegExp(r'[._+\-]')).where((p) => p.length >= 4),
    ];
  }

  Future<void> _ensureSecurityLoaded() async {
    if (_securityLoaded) return;
    _settings = await _settingsStore.load();
    _deviceLockSupported = await _authenticator.isSupported();
    _securityLoaded = true;
  }

  Future<void> _resolveVaultState(String uid) async {
    final backend = _backend;
    if (backend == null) return;
    try {
      await _ensureSecurityLoaded();
      final row = await backend.fetchKeyRow(uid);
      if (row == null) {
        _bundle = null;
        _wipeKey();
        _setState(AccountState.needsVaultSetup);
        return;
      }
      final bundle = KeyBundle.fromRow(row);
      if (bundle == null) {
        _setState(AccountState.guest);
        return;
      }
      _bundle = bundle;
      // A cached key cannot be checked without the passphrase. If it is stale,
      // the first failed decrypt calls [invalidateKey], which re-locks.
      var cached = await _cache.load(uid);
      if (cached != null && !_settings.rememberKey) {
        // "Ask every launch": a key left over from before is removed.
        await _cache.clear(uid);
        cached = null;
      }
      _hasCachedKey = cached != null;
      if (cached != null && !_enforceDeviceLock) {
        _masterKey = cached;
        _setState(AccountState.unlocked);
      } else {
        // Either nothing is kept, or the kept key waits behind the device lock.
        _wipeKey();
        _setState(AccountState.locked);
      }
    } catch (_) {
      // Offline or a server error: stay usable as a guest rather than blocking
      // the browser. The state is re-resolved on the next restore().
      _wipeKey();
      _setState(AccountState.guest);
    }
  }

  Future<void> _adoptKey(String uid, Uint8List key) async {
    _masterKey = key;
    _setState(AccountState.unlocked);
    if (_settings.rememberKey) {
      await _cache.save(uid, key);
      _hasCachedKey = true;
    } else {
      await _cache.clear(uid);
      _hasCachedKey = false;
    }
  }

  void _wipeKey() {
    _masterKey?.fillRange(0, _masterKey!.length, 0);
    _masterKey = null;
  }

  void _registerFailure() {
    _failedAttempts++;
    if (_failedAttempts >= 5) {
      _lockedUntil = DateTime.now().add(const Duration(minutes: 1));
      _failedAttempts = 0;
    }
  }

  void _setState(AccountState next) {
    _state = next;
    notifyListeners();
  }

  /// Same rules as desktop: valid e-mail, 12-128 character account password.
  static String? validateCredentials(String email, String password) {
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email) ||
        email.length > 254) {
      return 'Enter a valid e-mail address.';
    }
    if (password.length < 12) {
      return 'Account password must be at least 12 characters.';
    }
    if (password.length > 128) return 'Password is too long.';
    return null;
  }
}

/// Makes the [AccountService] available to the widget tree.
class AccountScope extends InheritedNotifier<AccountService> {
  const AccountScope({
    super.key,
    required AccountService service,
    required super.child,
  }) : super(notifier: service);

  static AccountService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AccountScope>();
    assert(scope != null, 'No AccountScope above this widget.');
    return scope!.notifier!;
  }
}
