import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/rendering/native_cdp_transport.dart';

/// A stand-in for the plugin: records what the transport asks of it and lets a
/// test answer calls and push events.
class _FakeHost implements CdpHost {
  final sent = <({String method, String params, String? session})>[];
  final subscribed = <String>[];
  final _events = StreamController<RawCdpEvent>.broadcast();
  Completer<String>? held;
  Object? failWith;
  String reply = '{}';

  void push(String method, Object params, {String? session}) => _events.add(
    RawCdpEvent(
      method: method,
      paramsJson: jsonEncode(params),
      sessionId: session,
    ),
  );

  void pushRaw(String method, String paramsJson) =>
      _events.add(RawCdpEvent(method: method, paramsJson: paramsJson));

  Future<void> hostGone() => _events.close();

  @override
  Stream<RawCdpEvent> get cdpEvents => _events.stream;

  @override
  Future<void> cdpSubscribe(List<String> events) async =>
      subscribed.addAll(events);

  @override
  Future<String> cdpSend(
    String method,
    String paramsJson, {
    String? sessionId,
  }) {
    sent.add((method: method, params: paramsJson, session: sessionId));
    final f = failWith;
    if (f != null) return Future.error(f);
    return held?.future ?? Future.value(reply);
  }
}

class _ThrowingSubscribe extends _FakeHost {
  @override
  Future<void> cdpSubscribe(List<String> events) =>
      Future.error(PlatformException(code: 'not_supported'));
}

void main() {
  group('NativeCdpTransport', () {
    test('subscribes to the requested events before it is returned', () async {
      final host = _FakeHost();
      final t = await NativeCdpTransport.attach(host, const [
        'Fetch.requestPaused',
        'Target.attachedToTarget',
      ]);
      expect(host.subscribed, [
        'Fetch.requestPaused',
        'Target.attachedToTarget',
      ]);
      expect(t.isOpen, isTrue);
      await t.close();
    });

    test('send encodes params and decodes the result', () async {
      final host = _FakeHost()..reply = '{"sessionId":"S1"}';
      final t = await NativeCdpTransport.attach(host, const []);
      final r = await t.send('Target.attachToTarget', {
        'targetId': 'T1',
        'flatten': true,
      });
      expect(r, {'sessionId': 'S1'});
      expect(host.sent.single.method, 'Target.attachToTarget');
      expect(jsonDecode(host.sent.single.params), {
        'targetId': 'T1',
        'flatten': true,
      });
      expect(host.sent.single.session, isNull);
      await t.close();
    });

    test('send without params sends an empty object, with the session', () async {
      final host = _FakeHost();
      final t = await NativeCdpTransport.attach(host, const []);
      await t.send('Fetch.enable', null, 'S9');
      expect(host.sent.single.params, '{}');
      expect(host.sent.single.session, 'S9');
      await t.close();
    });

    test('an empty or non-object result becomes an empty map', () async {
      final host = _FakeHost()..reply = '';
      final t = await NativeCdpTransport.attach(host, const []);
      expect(await t.send('Page.enable'), isEmpty);
      host.reply = '[1,2]';
      expect(await t.send('Page.enable'), isEmpty);
      await t.close();
    });

    test('a protocol error becomes a CdpException carrying the method', () async {
      final host = _FakeHost()
        ..failWith = PlatformException(code: 'method_failed', message: 'nope');
      final t = await NativeCdpTransport.attach(host, const []);
      await expectLater(
        t.send('Fetch.enable'),
        throwsA(
          isA<CdpException>()
              .having((e) => e.method, 'method', 'Fetch.enable')
              .having((e) => e.message, 'message', contains('nope')),
        ),
      );
      await t.close();
    });

    test('a call that never answers times out', () async {
      final host = _FakeHost()..held = Completer<String>();
      final t = await NativeCdpTransport.attach(
        host,
        const [],
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(t.send('Page.enable'), throwsA(isA<TimeoutException>()));
      await t.close();
    });

    test('events are decoded with their session id', () async {
      final host = _FakeHost();
      final t = await NativeCdpTransport.attach(host, const ['X.y']);
      final got = <CdpEvent>[];
      final sub = t.events.listen(got.add);
      host.push('Fetch.requestPaused', {'requestId': 'R1'}, session: 'S2');
      host.push('Target.detachedFromTarget', {'sessionId': 'S2'});
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => e.method), [
        'Fetch.requestPaused',
        'Target.detachedFromTarget',
      ]);
      expect(got.first.params['requestId'], 'R1');
      expect(got.first.sessionId, 'S2');
      expect(got.last.sessionId, isNull);
      await sub.cancel();
      await t.close();
    });

    test('an event with malformed params is dropped, not fatal', () async {
      final host = _FakeHost();
      final t = await NativeCdpTransport.attach(host, const ['X.y']);
      final got = <CdpEvent>[];
      final sub = t.events.listen(got.add);
      host.pushRaw('Bad.event', '{not json');
      host.pushRaw('Empty.event', '');
      host.push('Good.event', {'a': 1});
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => e.method), ['Empty.event', 'Good.event']);
      expect(got.first.params, isEmpty);
      await sub.cancel();
      await t.close();
    });

    test('close fails calls still in flight and refuses new ones', () async {
      final host = _FakeHost()..held = Completer<String>();
      final t = await NativeCdpTransport.attach(host, const []);
      final pending = t.send('Page.enable');
      final settled = expectLater(pending, throwsA(isA<StateError>()));
      await t.close();
      await settled;
      expect(t.isOpen, isFalse);
      await expectLater(t.send('Page.enable'), throwsA(isA<StateError>()));
    });

    test('the transport closes itself when the webview goes away', () async {
      final host = _FakeHost()..held = Completer<String>();
      final t = await NativeCdpTransport.attach(host, const ['X.y']);
      final pending = t.send('Page.enable');
      final settled = expectLater(pending, throwsA(isA<StateError>()));
      var done = false;
      t.events.listen((_) {}, onDone: () => done = true);
      await host.hostGone();
      await settled;
      await Future<void>.delayed(Duration.zero);
      expect(t.isOpen, isFalse);
      expect(done, isTrue);
    });

    test('a failed subscribe is reported, not swallowed', () async {
      await expectLater(
        NativeCdpTransport.attach(_ThrowingSubscribe(), const ['X.y']),
        throwsA(isA<PlatformException>()),
      );
    });

    test('close is idempotent', () async {
      final t = await NativeCdpTransport.attach(_FakeHost(), const []);
      await t.close();
      await t.close();
      expect(t.isOpen, isFalse);
    });
  });
}
