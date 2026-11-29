import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/services/download_service.dart';
import 'package:saboor_browser/utils/download_paths.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

void main() {
  group('downloadFilenameFromUrl', () {
    test('uses the last path segment', () {
      expect(
        downloadFilenameFromUrl('https://example.com/a/b/file.zip'),
        'file.zip',
      );
    });

    test('percent-decodes the segment', () {
      expect(
        downloadFilenameFromUrl('https://example.com/my%20report.pdf'),
        'my report.pdf',
      );
    });

    test('ignores query strings and fragments', () {
      expect(
        downloadFilenameFromUrl('https://example.com/file.zip?token=abc#frag'),
        'file.zip',
      );
    });

    test('replaces characters Windows forbids in file names', () {
      expect(
        downloadFilenameFromUrl('https://example.com/a:b|c?d*e.zip'),
        'a_b_c',
      );
    });

    test('falls back to a timestamped name for directory-like URLs', () {
      expect(
        downloadFilenameFromUrl('https://example.com/'),
        startsWith('download_'),
      );
      expect(
        downloadFilenameFromUrl('https://example.com'),
        startsWith('download_'),
      );
    });

    test('falls back when the segment is only dots', () {
      expect(
        downloadFilenameFromUrl('https://example.com/...'),
        startsWith('download_'),
      );
    });

    test('never leaks a path separator via encoded traversal', () {
      final name = downloadFilenameFromUrl(
        'https://example.com/%2e%2e%2f%2e%2e%2fetc%2fpasswd',
      );
      expect(name.contains(Platform.pathSeparator), isFalse);
      expect(name.contains('/'), isFalse);
    });
  });

  group('uniqueDownloadFilename', () {
    late Directory temporaryDirectory;

    setUp(() async {
      temporaryDirectory = await Directory.systemTemp.createTemp('saboor_dl_');
    });

    tearDown(() async {
      if (temporaryDirectory.existsSync()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('keeps the name when the destination is free', () {
      expect(
        uniqueDownloadFilename(temporaryDirectory.path, 'file.zip'),
        'file.zip',
      );
    });

    test(
      'inserts a counter before the extension when the file exists',
      () async {
        File(
          '${temporaryDirectory.path}${Platform.pathSeparator}file.zip',
        ).writeAsStringSync('x');
        expect(
          uniqueDownloadFilename(temporaryDirectory.path, 'file.zip'),
          'file (1).zip',
        );
      },
    );

    test('increments past existing duplicates', () async {
      final separator = Platform.pathSeparator;
      File(
        '${temporaryDirectory.path}${separator}file.zip',
      ).writeAsStringSync('x');
      File(
        '${temporaryDirectory.path}${separator}file (1).zip',
      ).writeAsStringSync('x');
      File(
        '${temporaryDirectory.path}${separator}file (2).zip',
      ).writeAsStringSync('x');
      expect(
        uniqueDownloadFilename(temporaryDirectory.path, 'file.zip'),
        'file (3).zip',
      );
    });

    test('handles names without an extension', () async {
      File(
        '${temporaryDirectory.path}${Platform.pathSeparator}README',
      ).writeAsStringSync('x');
      expect(
        uniqueDownloadFilename(temporaryDirectory.path, 'README'),
        'README (1)',
      );
    });
  });

  group('displayUrlForDownload', () {
    test('keeps ordinary addresses', () {
      expect(displayUrlForDownload('https://example.com/a.zip'), 'https://example.com/a.zip');
    });

    test('a data: download shows only its type, never its megabytes', () {
      final big = 'data:application/pdf;base64,${'A' * 5000000}';
      final shown = displayUrlForDownload(big);
      expect(shown.length, lessThan(120));
      expect(shown, startsWith('data:application/pdf;base64'));
    });

    test('caps an absurdly long address', () {
      final shown = displayUrlForDownload('https://example.com/${'a' * 10000}');
      expect(shown.length, lessThan(2100));
    });
  });

  test('Explorer gets /select, and the path as two arguments', () {
    expect(explorerSelectArgs(r'E:\Downloads\My File (1).pdf'), ['/select,', r'E:\Downloads\My File (1).pdf']);
  });

  group('download events', () {
    late DownloadService service;
    late List<DownloadNotice> notices;
    late StreamSubscription<DownloadNotice> sub;

    setUp(() {
      service = DownloadService.instance;
      notices = [];
      sub = service.notices.listen(notices.add);
    });
    tearDown(() => sub.cancel());

    WebviewDownloadEvent ev(WebviewDownloadEventKind k, String url, String path, int got, int total, {int reason = 0}) =>
        WebviewDownloadEvent(k, url, path, got, total, interruptReason: reason);

    String tempPath(String name) =>
        '${Directory.systemTemp.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_$name';

    test('announces start and finish, not progress', () async {
      final path = tempPath('a.zip');
      const url = 'https://example.com/announce.zip';
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadStarted, url, path, 0, 10));
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadProgress, url, path, 5, 10));
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadCompleted, url, path, 10, 10));
      await Future<void>.delayed(Duration.zero);
      expect(notices.map((n) => n.phase), [DownloadPhase.started, DownloadPhase.completed]);
      expect(notices.first.item.filename, endsWith('_a.zip'));
    });

    test('an interrupted download becomes failed with a reason, not "downloading" forever', () async {
      final path = tempPath('b.zip');
      const url = 'https://example.com/blocked.zip';
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadStarted, url, path, 0, 100));
      final item = service.items.firstWhere((i) => i.url == url);
      final activeBefore = service.activeDownloadsCount.value;
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadInterrupted, url, path, 40, 100, reason: 6),
      );
      await Future<void>.delayed(Duration.zero);
      expect(item.status, DownloadStatus.failed);
      expect(item.errorMessage, contains('malicious'));
      expect(item.completedAt, isNotNull);
      expect(service.activeDownloadsCount.value, activeBefore - 1);
      expect(notices.last.phase, DownloadPhase.failed);
    });

    test('a user cancel is recorded as cancelled', () {
      final path = tempPath('c.zip');
      const url = 'https://example.com/cancelled.zip';
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadStarted, url, path, 0, 100));
      final item = service.items.firstWhere((i) => i.url == url);
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadInterrupted, url, path, 1, 100, reason: 26),
      );
      expect(item.status, DownloadStatus.cancelled);
    });

    test('a huge data: URL is stored as its short form and later events still find it', () {
      final big = 'data:text/plain;base64,${'B' * 200000}';
      final path = tempPath('d.txt');
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadStarted, big, path, 0, 0));
      final item = service.items.firstWhere((i) => i.localPath == path);
      expect(item.url.length, lessThan(120));
      // An event without a path (found by address) must still match.
      service.handleWebviewDownloadEvent(ev(WebviewDownloadEventKind.downloadCompleted, big, '', 5, 5));
      expect(item.status, DownloadStatus.completed);
    });

    test('an event for a download nobody started is ignored', () {
      final before = service.items.length;
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadProgress, 'https://example.com/ghost.zip', '', 1, 2),
      );
      expect(service.items.length, before);
    });
  });

  test('tracks WebView2 download start, progress, and completion', () {
    final service = DownloadService.instance;
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}webview_${DateTime.now().microsecondsSinceEpoch}.zip';
    const url = 'https://example.com/archive.zip';

    service.handleWebviewDownloadEvent(
      WebviewDownloadEvent(
        WebviewDownloadEventKind.downloadStarted,
        url,
        path,
        0,
        1024,
      ),
    );
    final item = service.items.firstWhere((item) => item.url == url);
    service.handleWebviewDownloadEvent(
      WebviewDownloadEvent(
        WebviewDownloadEventKind.downloadProgress,
        url,
        path,
        512,
        1024,
      ),
    );

    expect(item.status, DownloadStatus.downloading);
    expect(item.downloadedBytes, 512);
    expect(item.totalBytes, 1024);
    expect(item.localPath, path);
    expect(service.activeDownloadsCount.value, 1);

    service.handleWebviewDownloadEvent(
      WebviewDownloadEvent(
        WebviewDownloadEventKind.downloadCompleted,
        url,
        path,
        1024,
        1024,
      ),
    );

    expect(item.status, DownloadStatus.completed);
    expect(item.downloadedBytes, 1024);
    expect(item.completedAt, isNotNull);
    expect(service.activeDownloadsCount.value, 0);
  });
}
