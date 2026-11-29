import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/password_sync.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/services/cloud_store.dart';

class _Keys implements VaultKeySource {
  _Keys({this.userId, this.masterKey});

  @override
  String? userId;
  @override
  Uint8List? masterKey;

  @override
  Future<void> invalidateKey() async => masterKey = null;
}

/// The server: it only ever stores what it is given.
class _Server implements RecordApi {
  final Map<String, RecordRow> rows = {};
  bool offline = false;
  int calls = 0;

  String _k(String p, String kind, String id) => '$p|$kind|$id';

  @override
  Future<void> upsert(List<RecordRow> batch) async {
    calls++;
    if (offline) throw Exception('network down');
    for (final r in batch) {
      rows[_k(r.profileId, r.kind, r.recordId)] = r;
    }
  }

  @override
  Future<List<RecordRow>> fetch({
    required String profileId,
    required String kind,
    required int limit,
  }) async {
    calls++;
    if (offline) throw Exception('network down');
    return rows.values
        .where((r) => r.profileId == profileId && r.kind == kind)
        .take(limit)
        .toList();
  }

  @override
  Future<void> delete({
    required String profileId,
    required String kind,
    required List<String> recordIds,
  }) async {
    calls++;
    if (offline) throw Exception('network down');
    for (final id in recordIds) {
      rows.remove(_k(profileId, kind, id));
    }
  }

  @override
  Future<void> deleteKind({
    required String profileId,
    required String kind,
  }) async {
    rows.removeWhere((_, r) => r.profileId == profileId && r.kind == kind);
  }
}

class _Device {
  _Device(_Server server, Uint8List key, {String user = 'user-1', int Function()? clock})
    : keys = _Keys(userId: user, masterKey: key),
      vault = PasswordVault.memory(clock: clock) {
    cloud = CloudStore(
      api: server,
      keys: keys,
      autoFlush: false,
      retryDelay: const Duration(days: 1),
    );
    sync = PasswordSync(vault: vault, cloud: cloud, keys: keys);
  }

  final _Keys keys;
  final PasswordVault vault;
  late final CloudStore cloud;
  late final PasswordSync sync;
}

void main() {
  final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
  var tick = 1000000;
  int clock() => tick += 10;

  late _Server server;

  setUp(() {
    server = _Server();
    tick = 1000000;
  });

  test('the server stores ciphertext only: no site, user or password', () async {
    final a = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://bank.example', username: 'ann@secret.org', password: 'hunter2-XYZ');
    await a.sync.syncNow();
    expect(server.rows, hasLength(1));
    final row = server.rows.values.single;
    expect(row.kind, 'password');
    for (final needle in ['hunter2', 'ann@secret', 'bank.example', 'example']) {
      expect(row.ciphertext.contains(needle), isFalse, reason: needle);
    }
    // The record id carries no information about the site or the account.
    expect(row.recordId.contains('bank'), isFalse);
    expect(row.recordId.length, 22);
    expect(a.vault.dirtyIds, isEmpty);
  });

  test('a second device receives the logins', () async {
    final a = _Device(server, key, clock: clock);
    final b = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-a');
    await a.sync.syncNow();
    await b.sync.syncNow();
    final got = b.vault.findLogin('https://example.com', 'ann')!;
    expect(got.password, 'pw-a');
    expect(b.vault.owner, 'user-1');
  });

  test('a deletion on one device removes the login on the other', () async {
    final a = _Device(server, key, clock: clock);
    final b = _Device(server, key, clock: clock);
    final e = a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw').entry!;
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.vault.loginCount, 1);

    b.vault.delete(e.id);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.vault.loginCount, 0);
    expect(a.vault.byId(e.id)!.deleted, isTrue);
    // A device that only has the old copy does not bring it back.
    await b.sync.syncNow();
    expect(b.vault.loginCount, 0);
  });

  test('the newer edit wins on both devices', () async {
    final a = _Device(server, key, clock: clock);
    final b = _Device(server, key, clock: clock);
    final e = a.vault.save(origin: 'https://example.com', username: 'ann', password: 'v1').entry!;
    await a.sync.syncNow();
    await b.sync.syncNow();
    a.vault.update(e.id, password: 'v2-from-a');
    b.vault.update(e.id, password: 'v3-from-b'); // later
    await a.sync.syncNow();
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.vault.byId(e.id)!.password, 'v3-from-b');
    expect(b.vault.byId(e.id)!.password, 'v3-from-b');
  });

  test('the same login saved separately on two devices is merged to one', () async {
    final a = _Device(server, key, clock: clock);
    final b = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'older');
    b.vault.save(origin: 'https://example.com', username: 'ann', password: 'newer');
    await a.sync.syncNow();
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.vault.loginCount, 1);
    expect(b.vault.loginCount, 1);
    expect(a.vault.logins.single.password, 'newer');
    expect(b.vault.logins.single.password, 'newer');
  });

  test('guests never touch the network', () async {
    final a = _Device(server, key, clock: clock);
    a.keys.userId = null;
    a.keys.masterKey = null;
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    await a.sync.syncNow();
    expect(server.calls, 0);
    expect(a.vault.owner, isNull);
  });

  test('a login made as a guest joins the account on sign-in', () async {
    final a = _Device(server, key, clock: clock);
    final saved = a.keys.userId;
    a.keys.userId = null;
    a.keys.masterKey = null;
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    a.keys.userId = saved;
    a.keys.masterKey = key;
    await a.sync.syncNow();
    expect(server.rows, hasLength(1));
    expect(a.vault.owner, 'user-1');
  });

  test("another account's logins never move into this account's cloud", () async {
    final a = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    await a.sync.syncNow(); // synced as user-1
    final serverB = _Server();
    final other = _Device(serverB, key, user: 'user-2', clock: clock);
    // Same vault, a different user signs in.
    final cloud2 = CloudStore(api: serverB, keys: other.keys, autoFlush: false);
    final sync2 = PasswordSync(vault: a.vault, cloud: cloud2, keys: other.keys);
    await sync2.syncNow();
    expect(serverB.rows, isEmpty);
    expect(a.vault.owner, 'user-2');
    expect(a.vault.loginCount, 0);
  });

  test('offline: nothing is lost, changes stay marked until uploaded', () async {
    final a = _Device(server, key, clock: clock);
    server.offline = true;
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    await a.sync.syncNow();
    expect(a.vault.loginCount, 1);
    expect(a.vault.dirtyIds, isNotEmpty);
    // Signing out now keeps the unsynced login on this device.
    a.sync.onSignedOut();
    expect(a.vault.loginCount, 1);
    expect(a.vault.owner, isNull);
  });

  test('signing out after a sync removes the logins from the device', () async {
    final a = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    await a.sync.pushBeforeSignOut();
    expect(a.vault.dirtyIds, isEmpty);
    a.sync.onSignedOut();
    expect(a.vault.loginCount, 0);
    expect(server.rows, hasLength(1)); // still in the cloud for next sign-in
  });

  test('records the server tampers with are ignored', () async {
    final a = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'good');
    a.vault.save(origin: 'https://other.com', username: 'bob', password: 'second');
    await a.sync.syncNow();
    final rows = server.rows.values.toList();
    // Garbage ciphertext and a ciphertext moved under another record id.
    server.rows['default|password|garbage-record-id'] = const RecordRow(
      profileId: 'default',
      kind: 'password',
      recordId: 'garbage-record-id',
      ciphertext: 'v1.AAAA.BBBB.CCCC',
    );
    server.rows['default|password|swapped-record-id-1'] = RecordRow(
      profileId: 'default',
      kind: 'password',
      recordId: 'swapped-record-id-1',
      ciphertext: rows.first.ciphertext,
    );
    final b = _Device(server, key, clock: clock);
    await b.sync.syncNow();
    expect(b.vault.loginCount, 2);
    expect(b.vault.allEntries.every((e) => e.id.length == 22), isTrue);
  });

  test('a wrong key reads nothing', () async {
    final a = _Device(server, key, clock: clock);
    a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw');
    await a.sync.syncNow();
    final wrong = Uint8List.fromList(List<int>.filled(32, 9));
    final b = _Device(server, wrong, clock: clock);
    await b.sync.syncNow();
    expect(b.vault.loginCount, 0);
  });

  test('a clock far in the future cannot win every later merge', () async {
    final a = _Device(server, key, clock: clock);
    final b = _Device(server, key, clock: clock);
    final e = a.vault.save(origin: 'https://example.com', username: 'ann', password: 'v1').entry!;
    await a.sync.syncNow();
    await b.sync.syncNow();
    // A device with a clock ten years ahead edits the record.
    final future = DateTime.now().millisecondsSinceEpoch + 10 * 365 * 86400000;
    final skewed = _Device(server, key, clock: () => future);
    await skewed.sync.syncNow();
    skewed.vault.update(e.id, password: 'v-skewed');
    await skewed.sync.syncNow();
    await b.sync.syncNow();
    expect(b.vault.byId(e.id)!.password, 'v-skewed');
    // b's own later edit (real clock) can still replace it after the clamp.
    expect(b.vault.byId(e.id)!.updatedAt, lessThan(future));
  });

  test('old tombstones are purged locally and from the cloud', () async {
    final a = _Device(server, key, clock: clock);
    final e = a.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw').entry!;
    await a.sync.syncNow();
    a.vault.delete(e.id);
    await a.sync.syncNow();
    expect(server.rows, hasLength(1)); // the tombstone
    // Pretend 200 days passed.
    final later = _Device(server, key, clock: () => tick + 200 * 86400000);
    later.vault.adoptOwner('user-1');
    await later.sync.syncNow();
    expect(server.rows, isEmpty);
    expect(later.vault.allEntries, isEmpty);
  });
}
