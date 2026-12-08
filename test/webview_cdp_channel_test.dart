import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/rendering/native_cdp_transport.dart';
import 'package:saboor_browser/rendering/webview_cdp_host.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

/// The Dart half of the plugin's in-process DevTools bridge. The native half
/// (webview_bridge.cc) must speak exactly this contract:
///
///   method  cdpSend       {method, params (JSON text), sessionId?} -> JSON text
///   method  cdpSubscribe  [eventName, ...]                         -> null
///   event   {type: 'cdpEvent', value: {method, params (JSON text), sessionId?}}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const plugin = MethodChannel('io.jns.webview.win');
  const instance = MethodChannel('io.jns.webview.win/7');
  const events = EventChannel('io.jns.webview.win/7/events');

  late List<MethodCall> calls;
  late MockStreamHandlerEventSink sink;
  Object? sendFailure;
  var reply = '{"ok":true}';

  Future<WebviewController> start() async {
    final c = WebviewController();
    await c.initialize();
    // The native side attaches its event handlers when Dart listens.
    return c;
  }

  setUp(() {
    calls = [];
    sendFailure = null;
    reply = '{"ok":true}';
    messenger.setMockMethodCallHandler(plugin, (call) async {
      if (call.method == 'initialize') return {'textureId': 7};
      return null;
    });
    messenger.setMockMethodCallHandler(instance, (call) async {
      calls.add(call);
      if (call.method == 'cdpSend') {
        final f = sendFailure;
        if (f != null) throw f;
        return reply;
      }
      return null;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(onListen: (args, s) => sink = s),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(plugin, null);
    messenger.setMockMethodCallHandler(instance, null);
    messenger.setMockStreamHandler(events, null);
  });

  group('cdpSend', () {
    test('passes method, params and session; returns the JSON text', () async {
      final c = await start();
      final r = await c.cdpSend(
        'Fetch.enable',
        paramsJson: '{"patterns":[]}',
        sessionId: 'S1',
      );
      expect(r, '{"ok":true}');
      final call = calls.singleWhere((m) => m.method == 'cdpSend');
      expect(call.arguments, {
        'method': 'Fetch.enable',
        'params': '{"patterns":[]}',
        'sessionId': 'S1',
      });
      await c.dispose();
    });

    test('defaults to empty params and no session', () async {
      final c = await start();
      await c.cdpSend('Page.enable');
      final call = calls.singleWhere((m) => m.method == 'cdpSend');
      expect(call.arguments, {
        'method': 'Page.enable',
        'params': '{}',
        'sessionId': null,
      });
      await c.dispose();
    });

    test('an engine error surfaces as a PlatformException', () async {
      final c = await start();
      sendFailure = PlatformException(code: 'method_failed', message: 'no');
      await expectLater(
        c.cdpSend('Fetch.enable'),
        throwsA(isA<PlatformException>()),
      );
      await c.dispose();
    });

    test('after dispose it fails fast and never reaches the engine', () async {
      final c = await start();
      await c.dispose();
      await expectLater(c.cdpSend('Page.enable'), throwsA(isA<StateError>()));
      expect(calls.where((m) => m.method == 'cdpSend'), isEmpty);
    });
  });

  group('cdpSubscribe', () {
    test('passes the event names', () async {
      final c = await start();
      await c.cdpSubscribe(['Fetch.requestPaused', 'Target.attachedToTarget']);
      final call = calls.singleWhere((m) => m.method == 'cdpSubscribe');
      expect(call.arguments, ['Fetch.requestPaused', 'Target.attachedToTarget']);
      await c.dispose();
    });

    test('after dispose it fails fast', () async {
      final c = await start();
      await c.dispose();
      await expectLater(c.cdpSubscribe(['X.y']), throwsA(isA<StateError>()));
    });
  });

  group('cdpEvents', () {
    test('delivers method, params text and session', () async {
      final c = await start();
      final got = <WebviewCdpEvent>[];
      final sub = c.cdpEvents.listen(got.add);
      await Future<void>.delayed(Duration.zero);
      sink.success({
        'type': 'cdpEvent',
        'value': {
          'method': 'Fetch.requestPaused',
          'params': '{"requestId":"R1"}',
          'sessionId': 'S1',
        },
      });
      sink.success({
        'type': 'cdpEvent',
        'value': {'method': 'Target.detachedFromTarget', 'params': '{}'},
      });
      await Future<void>.delayed(Duration.zero);
      expect(got, hasLength(2));
      expect(got[0].method, 'Fetch.requestPaused');
      expect(got[0].paramsJson, '{"requestId":"R1"}');
      expect(got[0].sessionId, 'S1');
      expect(got[1].sessionId, isNull);
      await sub.cancel();
      await c.dispose();
    });

    test('other events do not leak into the DevTools stream', () async {
      final c = await start();
      final got = <WebviewCdpEvent>[];
      final sub = c.cdpEvents.listen(got.add);
      await Future<void>.delayed(Duration.zero);
      sink.success({'type': 'urlChanged', 'value': 'https://a.test/'});
      await Future<void>.delayed(Duration.zero);
      expect(got, isEmpty);
      await sub.cancel();
      await c.dispose();
    });

    test('a malformed cdpEvent is ignored', () async {
      final c = await start();
      final got = <WebviewCdpEvent>[];
      final sub = c.cdpEvents.listen(got.add);
      await Future<void>.delayed(Duration.zero);
      sink.success({'type': 'cdpEvent', 'value': 'nonsense'});
      sink.success({
        'type': 'cdpEvent',
        'value': {'params': '{}'},
      });
      sink.success({
        'type': 'cdpEvent',
        'value': {'method': 'Ok.event', 'params': '{}'},
      });
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => e.method), ['Ok.event']);
      await sub.cancel();
      await c.dispose();
    });

    test('the stream ends when the controller is disposed', () async {
      final c = await start();
      final done = Completer<void>();
      c.cdpEvents.listen((_) {}, onDone: done.complete);
      await c.dispose();
      await done.future.timeout(const Duration(seconds: 1));
    });
  });

  group('NativeCdpTransport over a real controller', () {
    test('commands and events cross the plugin channel', () async {
      final c = await start();
      reply = '{"sessionId":"S5"}';
      final t = await NativeCdpTransport.attach(WebviewCdpHost(c), const [
        'Target.attachedToTarget',
      ]);
      expect(
        calls.singleWhere((m) => m.method == 'cdpSubscribe').arguments,
        ['Target.attachedToTarget'],
      );

      final r = await t.send('Target.attachToTarget', {'targetId': 'T1'});
      expect(r, {'sessionId': 'S5'});

      final got = <CdpEvent>[];
      final sub = t.events.listen(got.add);
      sink.success({
        'type': 'cdpEvent',
        'value': {
          'method': 'Target.attachedToTarget',
          'params': '{"sessionId":"S5"}',
        },
      });
      await Future<void>.delayed(Duration.zero);
      expect(got.single.method, 'Target.attachedToTarget');
      expect(got.single.params['sessionId'], 'S5');

      await sub.cancel();
      await c.dispose();
      // The controller closes its streams asynchronously; the transport
      // follows on the done event.
      await Future<void>.delayed(Duration.zero);
      expect(t.isOpen, isFalse);
    });
  });
}
