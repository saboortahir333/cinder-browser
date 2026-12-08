import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/secure_storage.dart';
import 'package:saboor_browser/security/stay_signed_in.dart';

/// "Ask every launch": the two secrets that keep a user signed in are written
/// only while the policy allows it.
void main() {
  late MemorySecretStore secrets;
  late StaySignedIn policy;
  late SecureSupabaseStorage session;
  late MasterKeyCache keys;
  final key = Uint8List.fromList(List<int>.generate(32, (i) => i));

  setUp(() {
    secrets = MemorySecretStore();
    policy = StaySignedIn();
    session = SecureSupabaseStorage(secrets, profileId: 'p1', policy: policy);
    keys = MasterKeyCache(secrets, policy: policy);
  });

  test('by default the session and the vault key are kept', () async {
    await session.persistSession('{"s":1}');
    await keys.save('u1', key);
    expect(await session.accessToken(), '{"s":1}');
    expect(await keys.load('u1'), key);
    expect(policy.askEveryLaunch, isFalse);
  });

  test('ask every launch: nothing is written for either secret', () async {
    await policy.setAskEveryLaunch(true);
    await session.persistSession('{"s":1}');
    await keys.save('u1', key);
    expect(await session.hasAccessToken(), isFalse);
    expect(await keys.load('u1'), isNull);
  });

  test('turning it on deletes what was already stored', () async {
    await session.persistSession('{"s":1}');
    await keys.save('u1', key);
    policy.addHooks(
      wipe: session.removePersistedSession,
      rewrite: () => session.persistSession('{"s":1}'),
    );
    policy.addHooks(
      wipe: () => keys.clear('u1'),
      rewrite: () => keys.save('u1', key),
    );

    expect(await policy.setAskEveryLaunch(true), isTrue);
    expect(await session.hasAccessToken(), isFalse);
    expect(await keys.load('u1'), isNull);
  });

  test('turning it off writes the current session and key again', () async {
    policy.addHooks(
      wipe: session.removePersistedSession,
      rewrite: () => session.persistSession('{"s":2}'),
    );
    policy.addHooks(
      wipe: () => keys.clear('u1'),
      rewrite: () => keys.save('u1', key),
    );
    await policy.setAskEveryLaunch(true);
    expect(await session.hasAccessToken(), isFalse);

    expect(await policy.setAskEveryLaunch(false), isTrue);
    expect(await session.accessToken(), '{"s":2}');
    expect(await keys.load('u1'), key);
  });

  test('a store that cannot be updated is reported, and the others still run', () async {
    var wiped = false;
    policy.addHooks(wipe: () async => throw StateError('disk'), rewrite: () async {});
    policy.addHooks(wipe: () async => wiped = true, rewrite: () async {});
    expect(await policy.setAskEveryLaunch(true), isFalse);
    expect(wiped, isTrue);
  });

  test('setting the same value twice does nothing the second time', () async {
    var wipes = 0;
    policy.addHooks(wipe: () async => wipes++, rewrite: () async {});
    await policy.setAskEveryLaunch(true);
    await policy.setAskEveryLaunch(true);
    expect(wipes, 1);
  });

  test('reset returns to the default and tells listeners', () async {
    await policy.setAskEveryLaunch(true);
    var notified = 0;
    policy.addListener(() => notified++);
    policy.reset();
    expect(policy.askEveryLaunch, isFalse);
    expect(notified, 1);
    policy.reset();
    expect(notified, 1, reason: 'already the default');
  });

  test('removing the session is never blocked by the policy (sign-out always wipes)', () async {
    await session.persistSession('{"s":1}');
    await policy.setAskEveryLaunch(true);
    await session.removePersistedSession();
    expect(await session.hasAccessToken(), isFalse);
    await keys.clear('u1');
  });

  test('main.dart applies the stored choice after unlock and resets it on sign-out', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('StaySignedIn.instance.addHooks('));
    expect(main, contains('setAskEveryLaunch('));
    expect(main, contains('kAskEveryLaunchPref'));
    expect(main, contains('stayPolicy.reset()'));
    // The choice is applied right after the preferences load, before anything
    // else reads them.
    expect(
      main.indexOf('PrefsStore.instance.load()'),
      lessThan(main.indexOf('setAskEveryLaunch(')),
    );
  });
}
