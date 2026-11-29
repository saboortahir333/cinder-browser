import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';

VaultEntry _login({String password = 'pw-1', String username = 'ann'}) =>
    VaultEntry(
      id: 'abcdefgh12345678',
      type: EntryType.login,
      origin: 'https://example.com',
      username: username,
      password: password,
      createdAt: 1000,
      updatedAt: 2000,
    );

void main() {
  test('JSON round-trips', () {
    final e = _login().copyWith(note: 'n', usedAt: 3000);
    final back = VaultEntry.tryFromJson(e.id, e.toJson())!;
    expect(back.origin, e.origin);
    expect(back.username, 'ann');
    expect(back.password, 'pw-1');
    expect(back.note, 'n');
    expect(back.usedAt, 3000);
    expect(back.updatedAt, 2000);
  });

  test('toString never contains the password or the user name', () {
    final text = _login(password: 'hunter2-SECRET', username: 'ann@x.org')
        .toString();
    expect(text.contains('hunter2'), isFalse);
    expect(text.contains('ann@x.org'), isFalse);
    expect(text.contains('redacted'), isTrue);
  });

  test('a tombstone keeps no secrets and is newer', () {
    final t = _login().copyWith(note: 'private').asTombstone(5000);
    expect(t.deleted, isTrue);
    expect(t.username, isEmpty);
    expect(t.password, isEmpty);
    expect(t.note, isEmpty);
    expect(t.updatedAt, 5000);
    final json = t.toJson();
    expect(json.containsKey('p'), isFalse);
    expect(json.containsKey('u'), isFalse);
    final back = VaultEntry.tryFromJson(t.id, json)!;
    expect(back.deleted, isTrue);
  });

  test('a tombstone is newer even when the clock went backwards', () {
    final t = _login().asTombstone(1);
    expect(t.updatedAt, greaterThan(2000));
  });

  test('malformed records are rejected, never half-trusted', () {
    final good = _login().toJson();
    expect(VaultEntry.tryFromJson('abcdefgh12345678', good), isNotNull);
    Map<String, dynamic> with_(String k, Object? v) => {...good, k: v};
    expect(VaultEntry.tryFromJson('short', good), isNull); // bad id
    expect(VaultEntry.tryFromJson('abcdefgh12345678', 'x'), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('t', 'admin')), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('o', 'javascript:1')), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('o', 'https://Example.com/path')), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('o', 5)), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('p', 5)), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('p', 'x' * 5000)), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('p', '')), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('m', 'now')), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('m', -1)), isNull);
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('l', 'x')), isNull);
    // A tombstone must not carry a password.
    expect(VaultEntry.tryFromJson('abcdefgh12345678', with_('d', true)), isNull);
  });

  test('record ids are 22 url-safe characters and do not repeat', () {
    final seen = <String>{};
    for (var i = 0; i < 500; i++) {
      final id = VaultEntry.newId();
      expect(id.length, 22);
      expect(VaultEntry.isValidId(id), isTrue);
      seen.add(id);
    }
    expect(seen.length, 500);
    expect(VaultEntry.newId(Random(1)), VaultEntry.newId(Random(1)));
  });

  test('never-save records carry no password', () {
    final e = VaultEntry(
      id: 'abcdefgh12345678',
      type: EntryType.never,
      origin: 'https://example.com',
      createdAt: 1,
      updatedAt: 1,
    );
    final back = VaultEntry.tryFromJson(e.id, e.toJson())!;
    expect(back.type, EntryType.never);
    expect(back.isLiveNever, isTrue);
  });
}
