import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/services/app_services.dart';
import 'package:saboor_browser/services/cloud_store.dart';
import 'package:saboor_browser/services/download_service.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

/// A stand-in for one tab's WebView2: records what it was asked and answers
/// as scripted.
class _FakeTransport {
  bool pauseAccepts = true;
  bool resumeAccepts = true;
  bool cancelAccepts = true;
  bool throws = false;
  final pauseCalls = <String>[];
  final resumeCalls = <String>[];
  final cancelCalls = <String>[];

  /// Runs inside the call, to simulate WebView2 reporting back while the
  /// request is still pending.
  Future<void> Function(String path)? duringCancel;
  Future<void> Function(String path)? duringPause;

  DownloadControl control(Object owner) => DownloadControl(
    owner: owner,
    pause: (path) async {
      pauseCalls.add(path);
      if (throws) throw StateError('channel closed');
      await duringPause?.call(path);
      return pauseAccepts;
    },
    resume: (path) async {
      resumeCalls.add(path);
      if (throws) throw StateError('channel closed');
      return resumeAccepts;
    },
    cancel: (path) async {
      cancelCalls.add(path);
      if (throws) throw StateError('channel closed');
      await duringCancel?.call(path);
      return cancelAccepts;
    },
  );
}

class _Keys implements VaultKeySource {
  _Keys(this.userId, this.masterKey);
  @override
  String? userId;
  @override
  Uint8List? masterKey;
  @override
  Future<void> invalidateKey() async => masterKey = null;
}

class _Api implements RecordApi {
  final Map<String, RecordRow> rows = {};
  @override
  Future<void> upsert(List<RecordRow> batch) async {
    for (final r in batch) {
      rows['${r.profileId}|${r.kind}|${r.recordId}'] = r;
    }
  }

  @override
  Future<List<RecordRow>> fetch({
    required String profileId,
    required String kind,
    required int limit,
  }) async => rows.values
      .where((r) => r.profileId == profileId && r.kind == kind)
      .take(limit)
      .toList();

  @override
  Future<void> delete({
    required String profileId,
    required String kind,
    required List<String> recordIds,
  }) async {
    for (final id in recordIds) {
      rows.remove('$profileId|$kind|$id');
    }
  }

  @override
  Future<void> deleteKind({
    required String profileId,
    required String kind,
  }) async => rows.removeWhere((_, r) => r.profileId == profileId && r.kind == kind);
}

void main() {
  late DownloadService service;
  late List<DownloadNotice> notices;
  late StreamSubscription<DownloadNotice> sub;
  late _FakeTransport transport;
  late Object tab;
  var counter = 0;

  setUp(() {
    service = DownloadService.instance;
    notices = [];
    sub = service.notices.listen(notices.add);
    transport = _FakeTransport();
    tab = Object();
  });
  tearDown(() => sub.cancel());

  WebviewDownloadEvent ev(
    WebviewDownloadEventKind kind,
    String path, {
    int got = 0,
    int total = 100,
    int reason = 0,
  }) => WebviewDownloadEvent(
    kind,
    'https://example.com/$path',
    path,
    got,
    total,
    interruptReason: reason,
  );

  /// Starts a download the way WebView2 would announce it.
  (DownloadItem, String) start({Object? owner, bool withControl = true}) {
    final path = 'C:\\Users\\test\\Downloads\\file_${counter++}.bin';
    service.handleWebviewDownloadEvent(
      ev(WebviewDownloadEventKind.downloadStarted, path),
      control: withControl ? transport.control(owner ?? tab) : null,
    );
    return (service.items.firstWhere((i) => i.localPath == path), path);
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('events', () {
    test('each event says what it did', () async {
      final path = 'C:\\dl\\outcomes_${counter++}.bin';
      final c = transport.control(tab);
      expect(
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadStarted, path),
          control: c,
        ),
        DownloadEventOutcome.started,
      );
      expect(
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadProgress, path, got: 10),
        ),
        DownloadEventOutcome.progressed,
      );
      expect(
        service.handleWebviewDownloadEvent(
          ev(
            WebviewDownloadEventKind.downloadInterrupted,
            path,
            got: 10,
            reason: kDownloadInterruptUserPaused,
          ),
        ),
        DownloadEventOutcome.paused,
      );
      expect(
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadCompleted, path, got: 100),
        ),
        DownloadEventOutcome.finished,
      );
      // The same completion reported again changes nothing and says nothing.
      expect(
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadCompleted, path, got: 100),
        ),
        DownloadEventOutcome.ignored,
      );
      await settle();
      expect(
        notices.map((n) => n.phase),
        [DownloadPhase.started, DownloadPhase.completed],
      );
    });

    test('an event for a download nobody started is ignored', () {
      expect(
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadProgress, r'C:\dl\ghost.bin'),
        ),
        DownloadEventOutcome.ignored,
      );
    });

    test('WebView2 reporting a pause marks it paused, not failed', () async {
      final (item, path) = start();
      service.handleWebviewDownloadEvent(
        ev(
          WebviewDownloadEventKind.downloadInterrupted,
          path,
          got: 40,
          reason: kDownloadInterruptUserPaused,
        ),
      );
      await settle();
      expect(item.status, DownloadStatus.paused);
      expect(item.errorMessage, isNull);
      expect(item.completedAt, isNull);
      expect(item.downloadedBytes, 40);
      expect(notices.where((n) => n.phase == DownloadPhase.failed), isEmpty);
    });

    test('a late progress report does not undo a pause', () {
      final (item, path) = start();
      service.handleWebviewDownloadEvent(
        ev(
          WebviewDownloadEventKind.downloadInterrupted,
          path,
          reason: kDownloadInterruptUserPaused,
        ),
      );
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadProgress, path, got: 41),
      );
      expect(item.status, DownloadStatus.paused);
      expect(item.speedBytesPerSec, 0);
    });

    test('a paused download can still fail, and then says why', () async {
      final (item, path) = start();
      service.handleWebviewDownloadEvent(
        ev(
          WebviewDownloadEventKind.downloadInterrupted,
          path,
          reason: kDownloadInterruptUserPaused,
        ),
      );
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadInterrupted, path, reason: 14),
      );
      await settle();
      expect(item.status, DownloadStatus.failed);
      expect(item.errorMessage, contains('connection'));
      expect(notices.last.phase, DownloadPhase.failed);
    });

    test('a user cancel is not announced as a failure', () async {
      final (item, path) = start();
      final outcome = service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadInterrupted, path, reason: 26),
      );
      await settle();
      expect(outcome, DownloadEventOutcome.finished);
      expect(item.status, DownloadStatus.cancelled);
      expect(notices.where((n) => n.phase == DownloadPhase.failed), isEmpty);
    });

    test('paused transfers are not counted as downloading', () {
      final (_, path) = start();
      final before = service.activeDownloadsCount.value;
      service.handleWebviewDownloadEvent(
        ev(
          WebviewDownloadEventKind.downloadInterrupted,
          path,
          reason: kDownloadInterruptUserPaused,
        ),
      );
      expect(service.activeDownloadsCount.value, before - 1);
    });
  });

  group('pause', () {
    test('asks WebView2 with the file path, then shows paused at once', () async {
      final (item, path) = start();
      final revision = service.revision.value;
      expect(await service.pause(item.id), isNull);
      expect(transport.pauseCalls, [path]);
      expect(item.status, DownloadStatus.paused);
      expect(service.revision.value, greaterThan(revision));
    });

    test('WebView2 refusing leaves it running and says so', () async {
      final (item, _) = start();
      transport.pauseAccepts = false;
      expect(await service.pause(item.id), 'Windows would not pause this download.');
      expect(item.status, DownloadStatus.downloading);
    });

    test('a failing channel is a refusal, never an exception', () async {
      final (item, _) = start();
      transport.throws = true;
      expect(await service.pause(item.id), isNotNull);
      expect(item.status, DownloadStatus.downloading);
    });

    test('pausing something already paused or unknown is explained', () async {
      final (item, _) = start();
      await service.pause(item.id);
      expect(await service.pause(item.id), 'That download is not running.');
      expect(await service.pause('no-such-id'), 'That download is not running.');
      expect(transport.pauseCalls, hasLength(1));
    });

    test('a download with no way to be controlled says so', () async {
      final (item, _) = start(withControl: false);
      expect(
        await service.pause(item.id),
        'This download can no longer be paused.',
      );
      expect(item.status, DownloadStatus.downloading);
    });

    test('if it finished while the request was in flight, it stays finished', () async {
      final (item, _) = start();
      transport
        ..pauseAccepts = false
        ..duringPause = (p) async {
          service.handleWebviewDownloadEvent(
            ev(WebviewDownloadEventKind.downloadCompleted, p, got: 100),
          );
        };
      expect(await service.pause(item.id), 'That download has already finished.');
      expect(item.status, DownloadStatus.completed);
    });

    test('the event arriving before the answer does not break anything', () async {
      final (item, _) = start();
      transport.duringPause = (p) async {
        service.handleWebviewDownloadEvent(
          ev(
            WebviewDownloadEventKind.downloadInterrupted,
            p,
            reason: kDownloadInterruptUserPaused,
          ),
        );
      };
      expect(await service.pause(item.id), isNull);
      expect(item.status, DownloadStatus.paused);
    });
  });

  group('resume', () {
    Future<DownloadItem> paused() async {
      final (item, _) = start();
      await service.pause(item.id);
      return item;
    }

    test('goes back to downloading and asks WebView2 with the same path', () async {
      final item = await paused();
      expect(await service.resume(item.id), isNull);
      expect(item.status, DownloadStatus.downloading);
      expect(transport.resumeCalls, [item.localPath]);
    });

    test('it can then finish normally', () async {
      final item = await paused();
      await service.resume(item.id);
      final outcome = service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadCompleted, item.localPath, got: 100),
      );
      await settle();
      expect(outcome, DownloadEventOutcome.finished);
      expect(item.status, DownloadStatus.completed);
      expect(notices.last.phase, DownloadPhase.completed);
    });

    test('pause and resume can repeat', () async {
      final item = await paused();
      for (var i = 0; i < 3; i++) {
        expect(await service.resume(item.id), isNull);
        expect(item.status, DownloadStatus.downloading);
        expect(await service.pause(item.id), isNull);
        expect(item.status, DownloadStatus.paused);
      }
    });

    test('a server that cannot resume leaves it paused and explains', () async {
      final item = await paused();
      transport.resumeAccepts = false;
      expect(
        await service.resume(item.id),
        'This download cannot be resumed. Cancel it and start it again.',
      );
      expect(item.status, DownloadStatus.paused);
    });

    test('resuming something that is not paused is explained', () async {
      final (item, _) = start();
      expect(await service.resume(item.id), 'That download is not paused.');
      expect(transport.resumeCalls, isEmpty);
    });

    test('a failing channel is a refusal, never an exception', () async {
      final item = await paused();
      transport.throws = true;
      expect(await service.resume(item.id), isNotNull);
      expect(item.status, DownloadStatus.paused);
    });
  });

  group('cancel', () {
    test('cancels a running download quietly', () async {
      final (item, path) = start();
      final active = service.activeDownloadsCount.value;
      expect(await service.cancel(item.id), isNull);
      await settle();
      expect(transport.cancelCalls, [path]);
      expect(item.status, DownloadStatus.cancelled);
      expect(item.errorMessage, 'Cancelled.');
      expect(item.completedAt, isNotNull);
      expect(service.activeDownloadsCount.value, active - 1);
      expect(notices.where((n) => n.phase == DownloadPhase.failed), isEmpty);
    });

    test('cancels a paused download', () async {
      final (item, _) = start();
      await service.pause(item.id);
      expect(await service.cancel(item.id), isNull);
      expect(item.status, DownloadStatus.cancelled);
    });

    test('WebView2 then reporting the cancel changes nothing more', () async {
      final (item, path) = start();
      await service.cancel(item.id);
      final revision = service.revision.value;
      final outcome = service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadInterrupted, path, reason: 26),
      );
      await settle();
      expect(outcome, DownloadEventOutcome.ignored);
      expect(service.revision.value, revision);
      expect(item.status, DownloadStatus.cancelled);
      expect(notices.where((n) => n.phase == DownloadPhase.failed), isEmpty);
    });

    test('the cancel report arriving before the answer is handled', () async {
      final (item, _) = start();
      transport.duringCancel = (p) async {
        service.handleWebviewDownloadEvent(
          ev(WebviewDownloadEventKind.downloadInterrupted, p, reason: 26),
        );
      };
      expect(await service.cancel(item.id), isNull);
      expect(item.status, DownloadStatus.cancelled);
      expect(item.errorMessage, 'Cancelled.');
    });

    test('cancelling twice is explained, and asks WebView2 only once', () async {
      final (item, _) = start();
      await service.cancel(item.id);
      expect(await service.cancel(item.id), 'That download is not running.');
      expect(transport.cancelCalls, hasLength(1));
    });

    test('WebView2 refusing leaves it as it was', () async {
      final (item, _) = start();
      transport.cancelAccepts = false;
      expect(await service.cancel(item.id), 'Windows would not cancel this download.');
      expect(item.status, DownloadStatus.downloading);
    });

    test('a finished download cannot be cancelled', () async {
      final (item, path) = start();
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadCompleted, path, got: 100),
      );
      expect(await service.cancel(item.id), 'That download is not running.');
      expect(item.status, DownloadStatus.completed);
    });

    test('a failing channel is a refusal, never an exception', () async {
      final (item, _) = start();
      transport.throws = true;
      expect(await service.cancel(item.id), isNotNull);
      expect(item.status, DownloadStatus.downloading);
    });
  });

  group('tabs and owners', () {
    test('live downloads are counted per tab, paused ones included', () async {
      final other = Object();
      final (a, _) = start();
      final (b, _) = start();
      final (c, _) = start(owner: other);
      expect(service.liveCountFor(tab), 2);
      expect(service.liveCountFor(other), 1);

      await service.pause(a.id);
      expect(service.liveCountFor(tab), 2); // paused is not over

      await service.cancel(b.id);
      expect(service.liveCountFor(tab), 1);

      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadCompleted, a.localPath, got: 100),
      );
      expect(service.liveCountFor(tab), 0);
      expect(service.liveCountFor(other), 1);
      expect(c.status, DownloadStatus.downloading);
      service.releaseOwner(other);
    });

    test('a tab with nothing downloading counts zero', () {
      expect(service.liveCountFor(Object()), 0);
    });

    test('closing the tab stops its downloads and says why', () async {
      final (running, _) = start();
      final (paused, _) = start();
      final (done, donePath) = start();
      await service.pause(paused.id);
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadCompleted, donePath, got: 100),
      );

      service.releaseOwner(tab);

      expect(running.status, DownloadStatus.cancelled);
      expect(running.errorMessage, 'Stopped when its tab was closed.');
      expect(paused.status, DownloadStatus.cancelled);
      expect(done.status, DownloadStatus.completed); // untouched
      expect(service.liveCountFor(tab), 0);
      // Nothing can be asked of a closed tab any more.
      expect(await service.resume(paused.id), 'That download is not paused.');
      expect(await service.cancel(running.id), 'That download is not running.');
    });

    test("closing one tab leaves another tab's downloads alone", () {
      final other = Object();
      final (mine, _) = start();
      final (theirs, _) = start(owner: other);
      service.releaseOwner(tab);
      expect(mine.status, DownloadStatus.cancelled);
      expect(theirs.status, DownloadStatus.downloading);
      service.releaseOwner(other);
    });

    test('releasing a tab with no downloads is harmless', () {
      service.releaseOwner(Object());
    });

    test('removing an entry from the list also drops its control', () async {
      final (item, _) = start();
      await service.deleteFromHistory(item.id);
      expect(await service.pause(item.id), 'That download is not running.');
      expect(service.liveCountFor(tab), 0);
    });

    test('clearMemory (sign-out) keeps transfers still going', () async {
      final (running, _) = start();
      final (paused, _) = start();
      await service.pause(paused.id);
      final (done, donePath) = start();
      service.handleWebviewDownloadEvent(
        ev(WebviewDownloadEventKind.downloadCompleted, donePath, got: 100),
      );
      service.clearMemory();
      expect(service.items, contains(running));
      expect(service.items, contains(paused));
      expect(service.items, isNot(contains(done)));
      service.releaseOwner(tab);
    });
  });

  group('history restored from the cloud', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    const user = 'aaaaaaaa-0000-0000-0000-000000000009';

    test('transfers that were running when the app closed show as stopped', () async {
      final api = _Api();
      CloudStore store() => CloudStore(
        api: api,
        keys: _Keys(user, key),
        profileId: 'default',
        autoFlush: false,
      );
      final writer = store();
      DownloadItem row(String id, DownloadStatus status) => DownloadItem(
        id: id,
        url: 'https://example.com/$id',
        filename: '$id.bin',
        totalBytes: 100,
        downloadedBytes: 40,
        status: status,
      );
      for (final r in [
        row('restored_running', DownloadStatus.downloading),
        row('restored_paused', DownloadStatus.paused),
        row('restored_done', DownloadStatus.completed),
        row('restored_failed', DownloadStatus.failed),
      ]) {
        writer.put('download', r.id, r.toSupabaseMap());
      }
      await writer.flush();

      AppServices.overrideCloud(store()); // a fresh start: nothing in memory
      await service.fetchHistoryFromCloud();

      DownloadItem get(String id) => service.items.firstWhere((i) => i.id == id);
      expect(get('restored_running').status, DownloadStatus.failed);
      expect(get('restored_running').errorMessage, 'Cinder closed before this finished.');
      expect(get('restored_paused').status, DownloadStatus.failed);
      expect(get('restored_done').status, DownloadStatus.completed);
      expect(get('restored_failed').status, DownloadStatus.failed);
      // They are not "active", so no Pause or Cancel would be offered for them.
      expect(DownloadService.isLive(get('restored_running').status), isFalse);
    });

    test('opening the list again does not lose a live or paused transfer', () async {
      final api = _Api();
      AppServices.overrideCloud(
        CloudStore(api: api, keys: _Keys(user, key), profileId: 'default', autoFlush: false),
      );
      final (running, _) = start();
      final (paused, _) = start();
      await service.pause(paused.id);

      await service.fetchHistoryFromCloud();

      expect(service.items, contains(running));
      expect(service.items, contains(paused));
      expect(paused.status, DownloadStatus.paused);
      expect(await service.resume(paused.id), isNull); // control survived
      service.releaseOwner(tab);
    });
  });
}
