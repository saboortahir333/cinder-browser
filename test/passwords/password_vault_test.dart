import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/security/secure_storage.dart';

void main() {
  late Directory dir;
  late MemorySecretStore secrets;
  var now = 1000000;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cinder-pwvault-');
    secrets = MemorySecretStore();
    now = 1000000;
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<PasswordVault> open({String profile = 'default'}) => PasswordVault.open(
    secrets: secrets,
    profileId: profile,
    directory: dir.path,
    saveDelay: Duration.zero,
    clock: () => now++,
  );

  PasswordVault memory() => PasswordVault.memory(clock: () => now++);

  group('saving and finding', () {
    test('save creates, then reports unchanged / updated', () {
      final v = memory();
      final a = v.save(origin: 'https://example.com/login', username: 'ann', password: 'one');
      expect(a.outcome, SaveOutcome.created);
      expect(a.entry!.origin, 'https://example.com');
      expect(v.save(origin: 'https://example.com', username: 'ann', password: 'one').outcome,
          SaveOutcome.unchanged);
      final u = v.save(origin: 'https://example.com', username: 'ANN', password: 'two');
      expect(u.outcome, SaveOutcome.updated);
      expect(u.entry!.id, a.entry!.id);
      expect(u.entry!.updatedAt, greaterThan(a.entry!.updatedAt));
      expect(v.loginCount, 1);
      expect(v.logins.single.password, 'two');
    });

    test('rejects what is not a web site or has no password', () {
      final v = memory();
      expect(v.save(origin: 'about:blank', username: 'a', password: 'x').outcome, SaveOutcome.rejected);
      expect(v.save(origin: 'https://example.com', username: 'a', password: '').outcome, SaveOutcome.rejected);
      expect(v.save(origin: 'https://example.com', username: 'a', password: 'x' * 5000).outcome,
          SaveOutcome.rejected);
      expect(v.loginCount, 0);
    });

    test('loginsForPage matches strictly and orders by recent use', () {
      final v = memory();
      final a = v.save(origin: 'https://example.com', username: 'a', password: '1').entry!;
      final b = v.save(origin: 'https://example.com', username: 'b', password: '2').entry!;
      v.save(origin: 'https://other.com', username: 'o', password: '3');
      v.save(origin: 'https://accounts.example.com', username: 's', password: '4');
      var hits = v.loginsForPage('https://www.example.com/signin');
      expect(hits.map((e) => e.username), ['b', 'a']); // newest first
      v.markUsed(a.id);
      hits = v.loginsForPage('https://example.com/');
      expect(hits.map((e) => e.username), ['a', 'b']);
      expect(v.loginsForPage('http://example.com/'), isEmpty); // downgrade
      expect(v.loginsForPage('https://evil.com/'), isEmpty);
      expect(v.loginsForPage('about:blank'), isEmpty);
      expect(b.id, isNotEmpty);
    });

    test('update edits, refuses collisions and invalid values', () {
      final v = memory();
      final a = v.save(origin: 'https://example.com', username: 'a', password: '1').entry!;
      final b = v.save(origin: 'https://example.com', username: 'b', password: '2').entry!;
      expect(v.update(a.id, password: 'new')!.password, 'new');
      expect(v.update(a.id, username: 'b'), isNull); // would duplicate b
      expect(v.update(a.id, password: ''), isNull);
      expect(v.update(a.id, origin: 'javascript:1'), isNull);
      expect(v.update('missing-id-0000', password: 'x'), isNull);
      expect(v.update(b.id, username: 'bb')!.username, 'bb');
    });

    test('delete leaves a tombstone, never a readable password', () {
      final v = memory();
      final a = v.save(origin: 'https://example.com', username: 'a', password: 'secret1').entry!;
      expect(v.delete(a.id), isTrue);
      expect(v.delete(a.id), isFalse);
      expect(v.loginCount, 0);
      final tomb = v.byId(a.id)!;
      expect(tomb.deleted, isTrue);
      expect(tomb.password, isEmpty);
      // A new login with the same user is a new record.
      final again = v.save(origin: 'https://example.com', username: 'a', password: 'secret2');
      expect(again.outcome, SaveOutcome.created);
      expect(again.entry!.id, isNot(a.id));
    });

    test('deleteAllLogins keeps the never-save list', () {
      final v = memory();
      v.save(origin: 'https://a.com', username: 'a', password: '1');
      v.save(origin: 'https://b.com', username: 'b', password: '2');
      v.setNeverSave('https://c.com', true);
      expect(v.deleteAllLogins(), 2);
      expect(v.loginCount, 0);
      expect(v.isNeverSaved('https://c.com'), isTrue);
    });

    test('never-save is per site and reversible', () {
      final v = memory();
      expect(v.isNeverSaved('https://example.com'), isFalse);
      v.setNeverSave('https://example.com/x', true);
      expect(v.isNeverSaved('https://www.example.com'), isTrue);
      expect(v.isNeverSaved('https://other.com'), isFalse);
      v.setNeverSave('https://example.com', true); // idempotent
      expect(v.neverSaveSites, hasLength(1));
      v.setNeverSave('https://example.com', false);
      expect(v.isNeverSaved('https://example.com'), isFalse);
    });

    test('the vault holds at most maxLogins', () {
      final v = memory();
      for (var i = 0; i < PasswordVault.maxLogins; i++) {
        expect(v.save(origin: 'https://s$i.com', username: 'u', password: 'p').outcome,
            SaveOutcome.created);
      }
      expect(v.save(origin: 'https://one-more.com', username: 'u', password: 'p').outcome,
          SaveOutcome.full);
    });

    test('reused passwords are found', () {
      final v = memory();
      final a = v.save(origin: 'https://a.com', username: 'u', password: 'same').entry!;
      final b = v.save(origin: 'https://b.com', username: 'u', password: 'same').entry!;
      v.save(origin: 'https://c.com', username: 'u', password: 'different');
      expect(v.reusedPasswordIds, {a.id, b.id});
    });

    test('search matches site, user and note', () {
      final v = memory();
      final e = v.save(origin: 'https://www.bank.example', username: 'Ann@x.org', password: '1', note: 'savings').entry!;
      expect(PasswordVault.matchesQuery(e, 'bank'), isTrue);
      expect(PasswordVault.matchesQuery(e, 'ANN@'), isTrue);
      expect(PasswordVault.matchesQuery(e, 'savings'), isTrue);
      expect(PasswordVault.matchesQuery(e, 'nope'), isFalse);
      expect(PasswordVault.matchesQuery(e, '  '), isTrue);
    });
  });

  group('import', () {
    test('adds, skips identical, keeps or replaces conflicting', () {
      final v = memory();
      v.save(origin: 'https://a.com', username: 'u', password: 'old');
      v.save(origin: 'https://b.com', username: 'u', password: 'same');
      final items = [
        const ImportedLogin(origin: 'https://a.com', username: 'u', password: 'new'),
        const ImportedLogin(origin: 'https://b.com', username: 'u', password: 'same'),
        const ImportedLogin(origin: 'https://c.com', username: 'u', password: 'fresh'),
        const ImportedLogin(origin: 'about:blank', username: 'u', password: 'bad'),
      ];
      var r = v.importLogins(items);
      expect((r.added, r.duplicates, r.conflicts, r.replaced), (1, 1, 1, 0));
      expect(v.findLogin('https://a.com', 'u')!.password, 'old');
      r = v.importLogins(items, replaceConflicts: true);
      expect((r.added, r.duplicates, r.replaced), (0, 2, 1));
      expect(v.findLogin('https://a.com', 'u')!.password, 'new');
    });
  });

  group('encrypted file', () {
    test('survives a restart', () async {
      final v = await open();
      expect(v.isPersistent, isTrue);
      v.save(origin: 'https://example.com', username: 'ann', password: 'hunter2-XYZ');
      v.setNeverSave('https://nope.com', true);
      v.offerToSave = false;
      await v.flush();

      final again = await open();
      expect(again.loadProblem, isNull);
      expect(again.logins.single.username, 'ann');
      expect(again.logins.single.password, 'hunter2-XYZ');
      expect(again.isNeverSaved('https://nope.com'), isTrue);
      expect(again.offerToSave, isFalse);
    });

    test('the file is ciphertext: no password, user or site in it', () async {
      final v = await open();
      v.save(origin: 'https://bank.example', username: 'ann@secret.org', password: 'hunter2-XYZ');
      await v.flush();
      final file = dir.listSync().whereType<File>().single;
      final raw = latin1.decode(file.readAsBytesSync());
      for (final needle in ['hunter2', 'ann@secret', 'bank.example', 'password', 'origin']) {
        expect(raw.contains(needle), isFalse, reason: needle);
      }
      expect(file.path.endsWith('passwords-default.cpv'), isTrue);
    });

    test('the key lives in the secret store, not beside the file', () async {
      final v = await open();
      v.save(origin: 'https://example.com', username: 'a', password: 'p');
      await v.flush();
      expect(await secrets.read(PasswordVault.secretKeyName('default')), isNotNull);
      final names = dir.listSync().map((e) => e.path).join();
      expect(names.contains('key'), isFalse);
    });

    test('a tampered file is set aside, never trusted or overwritten', () async {
      final v = await open();
      v.save(origin: 'https://example.com', username: 'a', password: 'p');
      await v.flush();
      final file = dir.listSync().whereType<File>().single;
      final bytes = file.readAsBytesSync();
      bytes[bytes.length ~/ 2] ^= 0xFF;
      file.writeAsBytesSync(bytes);

      final again = await open();
      expect(again.loadProblem, isNotNull);
      expect(again.loginCount, 0);
      expect(dir.listSync().any((e) => e.path.contains('.unreadable-')), isTrue);
      // The vault is usable and writes a fresh file.
      again.save(origin: 'https://example.com', username: 'b', password: 'q');
      await again.flush();
      expect((await open()).logins.single.username, 'b');
    });

    test('losing the key makes the file unreadable but it is kept', () async {
      final v = await open();
      v.save(origin: 'https://example.com', username: 'a', password: 'p');
      await v.flush();
      await secrets.delete(PasswordVault.secretKeyName('default'));
      final again = await open();
      expect(again.loadProblem, isNotNull);
      expect(again.loginCount, 0);
      expect(dir.listSync().any((e) => e.path.contains('.unreadable-')), isTrue);
    });

    test('a vault file cannot be moved onto another profile', () async {
      final v = await open(profile: 'work');
      v.save(origin: 'https://example.com', username: 'a', password: 'p');
      await v.flush();
      final work = File('${dir.path}${Platform.pathSeparator}passwords-work.cpv');
      // Same key, other profile name: the bound profile id must reject it.
      final key = await secrets.read(PasswordVault.secretKeyName('work'));
      await secrets.write(PasswordVault.secretKeyName('home'), key!);
      work.copySync('${dir.path}${Platform.pathSeparator}passwords-home.cpv');
      final home = await open(profile: 'home');
      expect(home.loginCount, 0);
      expect(home.loadProblem, isNotNull);
    });

    test('profiles are separate vaults', () async {
      final a = await open(profile: 'work');
      a.save(origin: 'https://example.com', username: 'w', password: 'p');
      await a.flush();
      final b = await open(profile: 'home');
      expect(b.loginCount, 0);
    });

    test('a bad profile id is refused', () async {
      expect(() => open(profile: '../evil'), throwsArgumentError);
    });

    test('writes are atomic: no temp file is left behind', () async {
      final v = await open();
      for (var i = 0; i < 5; i++) {
        v.save(origin: 'https://s$i.com', username: 'u', password: 'p$i');
      }
      await v.flush();
      expect(dir.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
    });

    test('a store that cannot keep a key leaves the vault in memory only', () async {
      final v = await PasswordVault.open(
        secrets: _AmnesiaStore(),
        profileId: 'default',
        directory: dir.path,
      );
      expect(v.isPersistent, isFalse);
      v.save(origin: 'https://example.com', username: 'a', password: 'p');
      await v.flush();
      expect(dir.listSync(), isEmpty);
    });

    test('a large vault round-trips (encrypted off the UI isolate)', () async {
      final v = await open();
      for (var i = 0; i < 600; i++) {
        v.save(origin: 'https://site$i.example', username: 'user$i@mail.test', password: 'pw-$i-${'x' * 40}');
      }
      await v.flush();
      final again = await open();
      expect(again.loginCount, 600);
      expect(again.findLogin('https://site599.example', 'user599@mail.test')!.password, startsWith('pw-599-'));
    });
  });

  group('owner and sign-out', () {
    test('adopting an owner marks everything for upload', () {
      final v = memory();
      v.save(origin: 'https://a.com', username: 'u', password: '1');
      expect(v.dirtyIds, isEmpty);
      v.adoptOwner('user-1');
      expect(v.owner, 'user-1');
      expect(v.dirtyIds, hasLength(1));
    });

    test('signing out removes synced records but keeps unsynced ones', () {
      final v = memory();
      final synced = v.save(origin: 'https://a.com', username: 'u', password: '1').entry!;
      v.adoptOwner('user-1');
      v.markSynced([synced.id]);
      final fresh = v.save(origin: 'https://b.com', username: 'u', password: '2').entry!;
      v.releaseOwner();
      expect(v.owner, isNull);
      expect(v.byId(synced.id), isNull);
      expect(v.byId(fresh.id), isNotNull); // never uploaded: not lost
      expect(v.dirtyIds, isEmpty);
    });
  });
}

/// A secret store that silently forgets everything.
class _AmnesiaStore implements SecretStore {
  @override
  Future<void> delete(String key) async {}
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
}
