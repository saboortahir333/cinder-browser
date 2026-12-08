import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saboor_browser/main.dart' as app;
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/services/download_service.dart';
import 'package:saboor_browser/ui/chrome/tab_chip.dart';

/// Real-app check of every common way a site starts a download. A local server
/// offers each pattern; the test clicks it with a real mouse event sent over
/// the DevTools protocol, then checks what Cinder's download manager recorded,
/// what reached the disk, and what happened to the tab strip.
///
/// Run: flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/downloads_e2e_test.dart
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpFor(WidgetTester t, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('every download pattern starts a download', (tester) async {
    // ---- local site -------------------------------------------------------
    final payload = Uint8List.fromList(List<int>.generate(300 * 1024, (i) => i % 251));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    final hits = <String>[];
    server.listen((req) async {
      final p = req.uri.path;
      hits.add('${req.method} $p');
      final r = req.response;
      switch (p) {
        case '/':
          r.headers.contentType = ContentType.html;
          r.write('''<!doctype html><meta charset="utf-8"><title>dl</title>
<style>a,button{display:block;margin:6px;padding:6px;font:16px sans-serif}</style>
<a id="attach" href="/attach.bin">attachment header</a>
<a id="dlattr" href="/plain.txt" download="named.txt">download attribute (same origin)</a>
<a id="mp3" href="/song.mp3" download>mp3 with download attribute</a>
<a id="mp3inline" href="/song2.mp3">mp3 plain link</a>
<a id="zip" href="/pack.zip">zip (not displayable)</a>
<a id="blank" href="/attach2.bin" target="_blank">attachment in new tab (_blank)</a>
<a id="blankdl" href="/attach3.bin" target="_blank" download>_blank + download attr</a>
<button id="winopen" onclick="window.open('/attach4.bin')">window.open(attachment)</button>
<button id="loc" onclick="location.href='/attach5.bin'">location.href=attachment</button>
<button id="blob" onclick="var a=document.createElement('a');a.href=window.URL.createObjectURL(new Blob(['hello blob']));a.download='blob.txt';document.body.appendChild(a);a.click()">blob download</button>
<button id="data" onclick="var a=document.createElement('a');a.href='data:text/plain;base64,aGVsbG8=';a.download='data.txt';document.body.appendChild(a);a.click()">data download</button>
<form id="postf" method="post" action="/post.bin"><button id="post">POST form returning attachment</button></form>
<a id="blankpage" href="/page2" target="_blank">ordinary page in new tab</a>
''');
        case '/auto':
          r.headers.contentType = ContentType.html;
          r.write('<!doctype html><title>auto</title><script>setTimeout(function(){window.open("/ad")},200)</script>auto popup');
        case '/page2':
          r.headers.contentType = ContentType.html;
          r.write('<!doctype html><title>page two</title><h1>second page</h1>');
        case '/attach.bin' || '/attach2.bin' || '/attach3.bin' || '/attach4.bin' || '/attach5.bin' || '/post.bin':
          r.headers.contentType = ContentType('application', 'octet-stream');
          r.headers.set('Content-Disposition', 'attachment; filename="${p.substring(1)}"');
          r.headers.contentLength = payload.length;
          r.add(payload);
        case '/plain.txt':
          r.headers.contentType = ContentType.text;
          r.write('plain text body');
        case '/song.mp3' || '/song2.mp3':
          r.headers.contentType = ContentType('audio', 'mpeg');
          r.headers.contentLength = payload.length;
          r.add(payload);
        case '/pack.zip':
          r.headers.contentType = ContentType('application', 'zip');
          r.headers.contentLength = payload.length;
          r.add(payload);
        default:
          r.statusCode = 404;
      }
      await r.close();
    });
    addTearDown(() => server.close(force: true));

    // Files this run created in the user's Downloads folder: removed at the end.
    final created = <String>{};
    addTearDown(() {
      for (final path in created) {
        try {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    });

    // ---- app --------------------------------------------------------------
    final port = RegExp(r'--remote-debugging-port=(\d+)')
        .firstMatch(Platform.environment['WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS'] ?? '')
        ?.group(1);
    // The engine's debugging port is opt-in (the app never needs it): this
    // test inspects the page from outside, so run it with CINDER_DEVTOOLS=1.
    expect(
      port,
      isNotNull,
      reason: 'the debugging port is opt-in: run with CINDER_DEVTOOLS=1',
    );
    await app.main(['--profile=e2e', '--cinder-devtools-port=$port', origin]);
    await pumpFor(tester, const Duration(seconds: 6));
    expect(hits, contains('GET /'), reason: 'the app loaded the test page');

    // ---- DevTools helper --------------------------------------------------
    String? mainTarget;
    Future<T?> withPage<T>(Future<T> Function(Future<Map<String, dynamic>> Function(String, [Map<String, dynamic>?]) send) steps) {
      return tester.runAsync(() async {
        final http = HttpClient();
        final req = await http.getUrl(Uri.parse('http://127.0.0.1:$port/json/version'));
        final body = await (await req.close()).transform(utf8.decoder).join();
        http.close();
        final ws = await WebSocket.connect((jsonDecode(body) as Map)['webSocketDebuggerUrl'] as String);
        final pending = <int, Completer<Map<String, dynamic>>>{};
        ws.listen((d) {
          final m = jsonDecode(d as String) as Map<String, dynamic>;
          final c = pending.remove(m['id']);
          if (c != null) c.complete((m['result'] as Map?)?.cast<String, dynamic>() ?? {'error': m['error']});
        });
        var n = 0;
        Future<Map<String, dynamic>> raw(String m, Map<String, dynamic>? params, [String? s]) {
          final i = ++n;
          final c = Completer<Map<String, dynamic>>();
          pending[i] = c;
          ws.add(jsonEncode({'id': i, 'method': m, 'params': ?params, 'sessionId': ?s}));
          return c.future.timeout(const Duration(seconds: 10));
        }

        try {
          final targets = await raw('Target.getTargets', null);
          final pages = (targets['targetInfos'] as List)
              .cast<Map>()
              .where((t) => t['type'] == 'page' && '${t['url']}'.startsWith(origin))
              .toList();
          if (pages.isEmpty) throw StateError('no page target for $origin');
          // The first page found is the opener; later tabs are popups. Stick
          // with the opener so scenarios do not drive a tab they opened.
          mainTarget ??= pages.first['targetId'] as String;
          final att = await raw('Target.attachToTarget', {'targetId': mainTarget, 'flatten': true});
          final s = att['sessionId'] as String;
          return await steps((m, [params]) => raw(m, params, s));
        } finally {
          await ws.close();
        }
      });
    }

    Future<void> goTo(String path) async {
      await withPage((send) => send('Page.navigate', {'url': '$origin$path'}));
      await pumpFor(tester, const Duration(milliseconds: 1500));
    }

    Future<void> click(String id) => withPage((send) async {
          final ev = await send('Runtime.evaluate', {
            'expression':
                '(function(){var e=document.getElementById("$id");var r=e.getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()',
            'returnByValue': true,
          });
          final xy = ((ev['result'] as Map)['value'] as List).cast<num>();
          for (final type in ['mouseMoved', 'mousePressed', 'mouseReleased']) {
            await send('Input.dispatchMouseEvent', {
              'type': type,
              'x': xy[0],
              'y': xy[1],
              'button': type == 'mouseMoved' ? 'none' : 'left',
              'clickCount': type == 'mouseMoved' ? 0 : 1,
            });
          }
        }).then((_) {});

    int tabCount() => find.byType(TabChip).evaluate().length;

    final report = <String>[];

    // WebView2 adds " (1)" when a file of that name already exists.
    bool named(DownloadItem e, String file) {
      final dot = file.lastIndexOf('.');
      final stem = RegExp.escape(file.substring(0, dot));
      final ext = RegExp.escape(file.substring(dot));
      return RegExp('^$stem( \\(\\d+\\))?$ext\$').hasMatch(e.filename);
    }

    /// Clicks [id] and waits for [file] to be recorded as completed.
    Future<void> download(String id, String file, {int tabDelta = 0}) async {
      await goTo('/');
      final before = DownloadService.instance.items.length;
      final tabsBefore = tabCount();
      final hitsBefore = hits.length;
      await click(id);
      List<DownloadItem> fresh() {
        final all = DownloadService.instance.items;
        return all.take(all.length - before).toList();
      }

      final end = DateTime.now().add(const Duration(seconds: 12));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
        if (fresh().any((e) => named(e, file) && e.status == DownloadStatus.completed)) break;
      }
      await pumpFor(tester, const Duration(milliseconds: 400));
      final f = fresh();
      for (final item in f) {
        if (item.localPath.isNotEmpty) created.add(item.localPath);
      }
      final done = f.where((e) => named(e, file)).toList();
      report.add(
        '$id: ${done.isEmpty ? "NO DOWNLOAD" : "${done.first.filename} ${done.first.status.name} ${done.first.downloadedBytes}/${done.first.totalBytes}"}'
        ' | tabs $tabsBefore->${tabCount()} | server: ${hits.sublist(hitsBefore).join(", ")}',
      );
      expect(done, isNotEmpty, reason: '$id: "$file" must appear in the download manager. Report so far:\n${report.join('\n')}');
      expect(done.first.status, DownloadStatus.completed, reason: '$id must finish');
      expect(done.first.downloadedBytes, greaterThan(0), reason: '$id wrote bytes');
      expect(File(done.first.localPath).existsSync(), isTrue, reason: '$id: file exists on disk at ${done.first.localPath}');
      expect(tabCount(), tabsBefore + tabDelta, reason: '$id: a download must not leave an empty tab behind');
    }

    await download('attach', 'attach.bin');
    await download('dlattr', 'named.txt');
    await download('mp3', 'song.mp3');
    await download('zip', 'pack.zip');
    await download('blankdl', 'attach3.bin');
    await download('loc', 'attach5.bin');
    await download('blob', 'blob.txt');
    await download('data', 'data.txt');
    await download('post', 'post.bin');

    // The cases that used to do nothing: the request never even reached the
    // network because every new-window request was dropped.
    await download('blank', 'attach2.bin');
    await download('winopen', 'attach4.bin');

    // A plain audio link plays inline, as in every browser; not a download.
    {
      await goTo('/');
      final before = DownloadService.instance.items.length;
      await click('mp3inline');
      await pumpFor(tester, const Duration(seconds: 2));
      expect(DownloadService.instance.items.length, before, reason: 'plain audio link is played, not downloaded');
      report.add('mp3inline: played inline (no download), as expected');
    }

    // A script opening a window without any click is held back (pop-up blocker).
    {
      final tabsBefore = tabCount();
      final hitsBefore = hits.length;
      await goTo('/auto');
      await pumpFor(tester, const Duration(seconds: 2));
      expect(hits.sublist(hitsBefore), isNot(contains('GET /ad')), reason: 'unrequested pop-up must not load');
      expect(tabCount(), tabsBefore, reason: 'unrequested pop-up must not open a tab');
      report.add('auto popup: blocked, no tab, /ad never requested');
    }

    // A click on an ordinary target=_blank link opens a tab (last: it moves focus).
    {
      await goTo('/');
      final tabsBefore = tabCount();
      final hitsBefore = hits.length;
      await click('blankpage');
      await pumpFor(tester, const Duration(seconds: 3));
      expect(hits.sublist(hitsBefore), contains('GET /page2'));
      expect(tabCount(), tabsBefore + 1, reason: 'target=_blank link opens a new tab');
      report.add('blankpage: opened in a new tab (tabs $tabsBefore->${tabCount()})');
    }

    // ignore: avoid_print
    print('DOWNLOAD_REPORT\n${report.join('\n')}');
    File('build/downloads_e2e.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync(report.join('\n'));
  });
}
