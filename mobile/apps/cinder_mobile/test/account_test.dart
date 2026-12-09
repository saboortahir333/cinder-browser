import 'package:cinder_core/cinder_core.dart';
import 'package:cinder_mobile/features/auth/account_backend.dart';
import 'package:cinder_mobile/features/auth/account_page.dart';
import 'package:cinder_mobile/features/auth/account_service.dart';
import 'package:cinder_mobile/features/auth/device_security.dart';
import 'package:cinder_mobile/features/auth/passphrase_meter.dart';
import 'package:cinder_mobile/features/auth/secret_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stand-in server: one account, one `user_keys` row, no network.
class FakeBackend implements AccountBackend {
  String? _uid;
  String? _email;
  Map<String, dynamic>? keyRow;
  bool confirmNeeded = false;
  bool rejectSignIn = false;

  @override
  String? get userId => _uid;
  @override
  String? get email => _email;

  @override
  Future<AuthOutcome> signUp(String email, String password) async {
    if (confirmNeeded) return const AuthOutcome.ok(needsEmailConfirmation: true);
    _uid = 'user-1';
    _email = email;
    return const AuthOutcome.ok();
  }

  @override
  Future<AuthOutcome> signIn(String email, String password) async {
    if (rejectSignIn) return const AuthOutcome.fail('E-mail or password is incorrect.');
    _uid = 'user-1';
    _email = email;
    return const AuthOutcome.ok();
  }

  @override
  Future<void> signOut() async => _uid = null;

  @override
  Future<Map<String, dynamic>?> fetchKeyRow(String userId) async => keyRow;

  @override
  Future<void> insertKeyRow(Map<String, dynamic> row) async => keyRow = row;

  @override
  Future<bool> replaceKeyRow({
    required String userId,
    required String previousWrappedKey,
    required Map<String, dynamic> row,
  }) async {
    if (keyRow?['wrapped_master_key'] != previousWrappedKey) return false;
    keyRow = row;
    return true;
  }
}

const _light = KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1);
const _email = 'sam@example.com';
const _account = 'a-long-account-password';
const _pass = 'maple-orbit-lantern-gravel-ember-quartz';

AccountService _service(FakeBackend b, SecretStore s, {bool upgrade = false}) =>
    AccountService(
      backend: b,
      secrets: s,
      kdfParams: _light,
      upgradeWeakKdf: upgrade,
    );

Future<String> _newVault(FakeBackend backend, SecretStore secrets) async {
  final a = _service(backend, secrets);
  await a.signIn(_email, _account);
  final created = await a.createVault(_pass);
  expect(created.ok, isTrue, reason: created.message);
  return created.recoveryKey!;
}

void main() {
  group('account service', () {
    test('new account: sign in, create vault, end up unlocked', () async {
      final backend = FakeBackend();
      final a = _service(backend, MemorySecretStore());
      expect(a.state, AccountState.guest);

      expect((await a.signIn(_email, _account)).ok, isTrue);
      expect(a.state, AccountState.needsVaultSetup);

      final weak = await a.createVault('short');
      expect(weak.ok, isFalse);
      expect(a.state, AccountState.needsVaultSetup);

      final created = await a.createVault(_pass);
      expect(created.ok, isTrue);
      expect(created.recoveryKey, isNotEmpty);
      expect(a.state, AccountState.unlocked);
      expect(a.masterKey, hasLength(32));

      // Only wrapped keys reach the server, never the passphrase or the key.
      final row = backend.keyRow!;
      expect(row.toString(), isNot(contains(_pass)));
      expect(row['kdf'], 'argon2id');
    });

    test('a passphrase containing the e-mail name is refused', () async {
      final a = _service(FakeBackend(), MemorySecretStore());
      await a.signIn('maple.orbit@example.com', _account);
      final result = await a.createVault(_pass); // contains "maple" and "orbit"
      expect(result.ok, isFalse);
    });

    test('relaunch on the same phone stays unlocked from Keystore', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      await _newVault(backend, secrets);

      final second = _service(backend, secrets);
      await second.restore();
      expect(second.state, AccountState.unlocked);
      expect(second.masterKey, hasLength(32));
    });

    test('a new phone needs the passphrase and opens the same vault', () async {
      final backend = FakeBackend();
      final first = _service(backend, MemorySecretStore());
      await first.signIn(_email, _account);
      await first.createVault(_pass);
      final original = List<int>.from(first.masterKey!);

      final phone2 = _service(backend, MemorySecretStore());
      await phone2.signIn(_email, _account);
      expect(phone2.state, AccountState.locked);

      expect((await phone2.unlock('not the passphrase at all')).ok, isFalse);
      expect(phone2.state, AccountState.locked);

      expect((await phone2.unlock(_pass)).ok, isTrue);
      expect(phone2.state, AccountState.unlocked);
      expect(phone2.masterKey, original);
    });

    test('the recovery key opens the vault too', () async {
      final backend = FakeBackend();
      final recovery = await _newVault(backend, MemorySecretStore());

      final phone2 = _service(backend, MemorySecretStore());
      await phone2.signIn(_email, _account);
      expect((await phone2.unlockWithRecoveryKey('AAAA-AAAA')).ok, isFalse);
      expect((await phone2.unlockWithRecoveryKey(recovery)).ok, isTrue);
      expect(phone2.state, AccountState.unlocked);
    });

    test('five wrong passphrases pause further tries', () async {
      final backend = FakeBackend();
      await _newVault(backend, MemorySecretStore());
      final phone2 = _service(backend, MemorySecretStore());
      await phone2.signIn(_email, _account);
      for (var i = 0; i < 5; i++) {
        await phone2.unlock('wrong passphrase number $i');
      }
      final blocked = await phone2.unlock(_pass);
      expect(blocked.ok, isFalse);
      expect(blocked.message, contains('Too many attempts'));
      expect(phone2.state, AccountState.locked);
    });

    test('sign out wipes the key and the cached copy', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      await _newVault(backend, secrets);

      final a = _service(backend, secrets);
      await a.restore();
      expect(a.state, AccountState.unlocked);
      await a.signOut();
      expect(a.state, AccountState.guest);
      expect(a.masterKey, isNull);

      final b = _service(backend, secrets);
      await b.signIn(_email, _account);
      expect(b.state, AccountState.locked, reason: 'cached key must be gone');
    });

    test('bad credentials are refused before reaching the server', () async {
      final backend = FakeBackend()..confirmNeeded = true;
      final a = _service(backend, MemorySecretStore());
      expect((await a.signUp('not-an-email', _account)).ok, isFalse);
      expect((await a.signUp(_email, 'short')).message, contains('12 characters'));
      final ok = await a.signUp(_email, _account);
      expect(ok.ok, isTrue);
      expect(ok.message, contains('Check your inbox'));
      expect(a.state, AccountState.guest);
    });

    test('a wrong account password is generic and counts as a failure', () async {
      final backend = FakeBackend()..rejectSignIn = true;
      final a = _service(backend, MemorySecretStore());
      final r = await a.signIn(_email, 'wrong-password-here');
      expect(r.ok, isFalse);
      expect(r.message, 'E-mail or password is incorrect.');
    });

    test('without a server the service reports sync is unavailable', () async {
      final a = AccountService(backend: null, secrets: MemorySecretStore());
      expect(a.isAvailable, isFalse);
      final r = await a.signIn(_email, _account);
      expect(r.ok, isFalse);
      expect(r.message, contains('not set up'));
    });

    test('an older, weaker vault is upgraded after unlock', () async {
      final backend = FakeBackend();
      await _newVault(backend, MemorySecretStore()); // light params = "old" vault
      final before = backend.keyRow!['wrapped_master_key'];

      final phone2 = _service(backend, MemorySecretStore(), upgrade: true);
      await phone2.signIn(_email, _account);
      expect((await phone2.unlock(_pass)).ok, isTrue);

      // The upgrade runs in the background; wait for it to land.
      for (var i = 0; i < 100 && backend.keyRow!['wrapped_master_key'] == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(backend.keyRow!['wrapped_master_key'], isNot(before));
      expect(backend.keyRow!['kdf_memory_kib'], VaultCrypto.defaultKdf.memoryKib);

      // And the vault still opens with the same passphrase.
      final phone3 = _service(backend, MemorySecretStore());
      await phone3.signIn(_email, _account);
      expect((await phone3.unlock(_pass)).ok, isTrue);
    });
  });

  group('hardening', () {
    late DateTime clockNow;

    AccountService secure(
      FakeBackend b,
      SecretStore s,
      FakeDeviceAuthenticator auth,
    ) =>
        AccountService(
          backend: b,
          secrets: s,
          kdfParams: _light,
          upgradeWeakKdf: false,
          authenticator: auth,
          clock: () => clockNow,
        );

    Future<AccountService> unlockedPhone(
      FakeBackend b,
      SecretStore s,
      FakeDeviceAuthenticator auth,
    ) async {
      final a = secure(b, s, auth);
      await a.signIn(_email, _account);
      expect((await a.createVault(_pass)).ok, isTrue);
      return a;
    }

    setUp(() => clockNow = DateTime(2026, 1, 1, 12));

    test('with a device lock, a relaunch waits for fingerprint', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      final auth = FakeDeviceAuthenticator();
      await unlockedPhone(backend, secrets, auth);

      final next = secure(backend, secrets, auth);
      await next.restore();
      expect(next.state, AccountState.locked);
      expect(next.masterKey, isNull, reason: 'key must not be in memory yet');
      expect(next.canUnlockWithDevice, isTrue);

      auth.approve = false;
      expect((await next.unlockWithDevice()).ok, isFalse);
      expect(next.state, AccountState.locked);
      expect(next.masterKey, isNull);

      auth.approve = true;
      expect((await next.unlockWithDevice()).ok, isTrue);
      expect(next.state, AccountState.unlocked);
      expect(next.masterKey, hasLength(32));
    });

    test('a phone with no screen lock cannot be unlocked by device auth', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      final auth = FakeDeviceAuthenticator(supported: false);
      await unlockedPhone(backend, secrets, auth);
      final next = secure(backend, secrets, auth);
      await next.restore();
      expect(next.canUnlockWithDevice, isFalse);
      expect((await next.unlockWithDevice()).ok, isFalse);
    });

    test('ask every launch keeps nothing and removes an older kept key', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(backend, secrets, auth);

      expect(
        (await a.updateSettings(a.settings.copyWith(rememberKey: false))).ok,
        isTrue,
      );
      final next = secure(backend, secrets, auth);
      await next.restore();
      expect(next.state, AccountState.locked);
      expect(next.canUnlockWithDevice, isFalse);
      expect(await MasterKeyCache(secrets).load('user-1'), isNull);

      // Typing the passphrase unlocks but still stores nothing.
      expect((await next.unlock(_pass)).ok, isTrue);
      expect(await MasterKeyCache(secrets).load('user-1'), isNull);

      // Turning it back on while unlocked keeps the key again.
      expect(
        (await next.updateSettings(next.settings.copyWith(rememberKey: true))).ok,
        isTrue,
      );
      expect(await MasterKeyCache(secrets).load('user-1'), isNotNull);
    });

    test('auto-lock drops the key after time away, not before', () async {
      final backend = FakeBackend();
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(backend, MemorySecretStore(), auth);

      a.onLifecycle(AppLifecycleState.paused);
      clockNow = clockNow.add(const Duration(minutes: 2));
      a.onLifecycle(AppLifecycleState.resumed);
      expect(a.state, AccountState.unlocked, reason: 'default is 5 minutes');

      a.onLifecycle(AppLifecycleState.paused);
      clockNow = clockNow.add(const Duration(minutes: 6));
      a.onLifecycle(AppLifecycleState.resumed);
      expect(a.state, AccountState.locked);
      expect(a.masterKey, isNull);
      expect(a.canUnlockWithDevice, isTrue);
      expect((await a.unlockWithDevice()).ok, isTrue);
    });

    test('immediate auto-lock wipes the key as the app is backgrounded', () async {
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(FakeBackend(), MemorySecretStore(), auth);
      expect(
        (await a.updateSettings(a.settings.copyWith(autoLockMinutes: 0))).ok,
        isTrue,
      );
      a.onLifecycle(AppLifecycleState.paused);
      expect(a.state, AccountState.locked);
      expect(a.masterKey, isNull);
    });

    test('auto-lock "never" and no-device-lock never lock', () async {
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(FakeBackend(), MemorySecretStore(), auth);
      await a.updateSettings(a.settings.copyWith(autoLockMinutes: -1));
      a.onLifecycle(AppLifecycleState.paused);
      clockNow = clockNow.add(const Duration(days: 3));
      a.onLifecycle(AppLifecycleState.resumed);
      expect(a.state, AccountState.unlocked);

      final plain = await unlockedPhone(
        FakeBackend(),
        MemorySecretStore(),
        FakeDeviceAuthenticator(supported: false),
      );
      plain.onLifecycle(AppLifecycleState.paused);
      clockNow = clockNow.add(const Duration(days: 3));
      plain.onLifecycle(AppLifecycleState.resumed);
      expect(plain.state, AccountState.unlocked, reason: 'nothing to gate with');
    });

    test('weakening the device lock needs the phone to confirm', () async {
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(FakeBackend(), MemorySecretStore(), auth);

      auth.approve = false;
      final denied = await a.updateSettings(
        a.settings.copyWith(requireDeviceLock: false),
      );
      expect(denied.ok, isFalse);
      expect(a.settings.requireDeviceLock, isTrue);

      auth.approve = true;
      expect(
        (await a.updateSettings(a.settings.copyWith(requireDeviceLock: false))).ok,
        isTrue,
      );
      expect(a.settings.requireDeviceLock, isFalse);
    });

    test('device lock cannot be switched on where the phone has none', () async {
      final secrets = MemorySecretStore();
      await SecuritySettingsStore(secrets).save(
        const SecuritySettings(requireDeviceLock: false),
      );
      final a = await unlockedPhone(
        FakeBackend(),
        secrets,
        FakeDeviceAuthenticator(supported: false),
      );
      final r = await a.updateSettings(a.settings.copyWith(requireDeviceLock: true));
      expect(r.ok, isFalse);
      expect(r.message, contains('screen lock'));
    });

    test('settings survive restart and bad stored values fall back to safe', () async {
      final secrets = MemorySecretStore();
      const custom = SecuritySettings(rememberKey: false, autoLockMinutes: 15);
      await SecuritySettingsStore(secrets).save(custom);
      expect(await SecuritySettingsStore(secrets).load(), custom);

      expect(SecuritySettings.decode('not json'), const SecuritySettings());
      expect(SecuritySettings.decode('[1,2]'), const SecuritySettings());
      expect(
        SecuritySettings.decode('{"autoLockMinutes": 99999, "rememberKey": "no"}'),
        const SecuritySettings(),
      );
    });

    test('sign out forgets the kept key even behind a device lock', () async {
      final backend = FakeBackend();
      final secrets = MemorySecretStore();
      final auth = FakeDeviceAuthenticator();
      final a = await unlockedPhone(backend, secrets, auth);
      await a.signOut();
      expect(await MasterKeyCache(secrets).load('user-1'), isNull);
      expect(a.canUnlockWithDevice, isFalse);
    });
  });

  group('passphrase meter', () {
    test('reads weak, short and strong phrases', () {
      expect(PassphraseMeter.read('').segments, 0);
      expect(PassphraseMeter.read('short').label, 'Too short');
      expect(PassphraseMeter.read(_pass).segments, greaterThanOrEqualTo(3));
    });
  });

  group('account page', () {
    Widget host(AccountService s) => AccountScope(
          service: s,
          child: const MaterialApp(home: AccountPage()),
        );

    testWidgets('explains when sync is not set up in this build', (tester) async {
      await tester.pumpWidget(
        host(AccountService(backend: null, secrets: MemorySecretStore())),
      );
      expect(find.text('Sync is not set up in this build'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);
    });

    testWidgets('guest sees the sign-in form and can switch to create account', (tester) async {
      await tester.pumpWidget(host(_service(FakeBackend(), MemorySecretStore())));
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      await tester.tap(find.text('Create a new account'));
      await tester.pump();
      expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
      expect(find.text('At least 12 characters'), findsOneWidget);
    });

    testWidgets('wrong credentials show an error in the form', (tester) async {
      final backend = FakeBackend()..rejectSignIn = true;
      await tester.pumpWidget(host(_service(backend, MemorySecretStore())));
      await tester.enterText(find.widgetWithText(TextField, 'E-mail'), _email);
      await tester.enterText(
        find.widgetWithText(TextField, 'Account password'),
        'wrong-password-here',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('E-mail or password is incorrect.'), findsOneWidget);
    });
  });
}
