import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/features/auth/secret_store.dart';
import 'package:cinder_mobile/features/welcome/welcome_gate.dart';
import 'package:cinder_mobile/features/welcome/welcome_page.dart';
import 'package:cinder_mobile/features/welcome/welcome_store.dart';

class _ThrowingStore implements SecretStore {
  @override
  Future<String?> read(String key) => throw StateError('keystore broken');
  @override
  Future<void> write(String key, String value) =>
      throw StateError('keystore broken');
  @override
  Future<void> delete(String key) => throw StateError('keystore broken');
}

class _HangingStore implements SecretStore {
  @override
  Future<String?> read(String key) => Completer<String?>().future;
  @override
  Future<void> write(String key, String value) => Completer<void>().future;
  @override
  Future<void> delete(String key) => Completer<void>().future;
}

Widget _app(WelcomeStore store, {bool reduceMotion = false}) {
  Widget app = MaterialApp(
    home: WelcomeGate(
      store: store,
      child: const Scaffold(body: Text('BROWSER_CHILD')),
    ),
  );
  if (reduceMotion) {
    app = MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: app,
    );
  }
  return app;
}

void main() {
  test('hasSeen is false then true after markSeen', () async {
    final store = WelcomeStore(MemorySecretStore());
    expect(await store.hasSeen(), isFalse);
    await store.markSeen();
    expect(await store.hasSeen(), isTrue);
  });

  test('hasSeen returns true when the store throws', () async {
    final store = WelcomeStore(_ThrowingStore());
    expect(await store.hasSeen(), isTrue);
    // markSeen must swallow the error too.
    await store.markSeen();
  });

  testWidgets('hasSeen returns true when the store never answers',
      (tester) async {
    final store = WelcomeStore(_HangingStore());
    final result = store.hasSeen();
    await tester.pump(const Duration(seconds: 3));
    expect(await result, isTrue);
  });

  testWidgets('gate shows the child immediately when already seen',
      (tester) async {
    final secrets = MemorySecretStore();
    final store = WelcomeStore(secrets);
    await store.markSeen();
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
  });

  testWidgets('gate shows the welcome when not seen and writes the flag at the end',
      (tester) async {
    final store = WelcomeStore(MemorySecretStore());
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    expect(find.byType(WelcomePage), findsOneWidget);
    expect(find.text('BROWSER_CHILD'), findsNothing);

    await tester.pump(WelcomePage.totalDuration + const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump();
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
    expect(await store.hasSeen(), isTrue);
  });

  testWidgets('tapping the welcome skips it and writes the flag',
      (tester) async {
    final store = WelcomeStore(MemorySecretStore());
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byType(WelcomePage));
    await tester.pump();
    await tester.pump();
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
    expect(await store.hasSeen(), isTrue);
  });

  testWidgets('Back during the welcome skips it instead of exiting',
      (tester) async {
    final store = WelcomeStore(MemorySecretStore());
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    expect(find.byType(WelcomePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
  });

  testWidgets('the welcome does not show again after finishing',
      (tester) async {
    final store = WelcomeStore(MemorySecretStore());
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    await tester.pump(WelcomePage.totalDuration + const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump();
    // Rebuild the whole tree the way a hot restart of the gate would.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(store));
    await tester.pump();
    await tester.pump();
    expect(find.byType(WelcomePage), findsNothing);
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
  });

  testWidgets('with reduced motion the welcome ends after about 1.5 seconds',
      (tester) async {
    final store = WelcomeStore(MemorySecretStore());
    await tester.pumpWidget(_app(store, reduceMotion: true));
    await tester.pump();
    await tester.pump();
    expect(find.byType(WelcomePage), findsOneWidget);
    expect(find.text('Cinder'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.byType(WelcomePage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump();
    expect(find.text('BROWSER_CHILD'), findsOneWidget);
  });

  testWidgets('Replay welcome route pops itself when finished', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(WelcomePage.route()),
            child: const Text('REPLAY'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('REPLAY'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(WelcomePage), findsOneWidget);
    await tester.pump(WelcomePage.totalDuration + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(WelcomePage), findsNothing);
    expect(find.text('REPLAY'), findsOneWidget);
  });
}
