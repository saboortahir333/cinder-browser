import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../models/download_item.dart';
import 'app_services.dart';
import '../utils/download_errors.dart';
import '../utils/download_paths.dart';

/// What happened to a download, for the UI to announce.
enum DownloadPhase { started, completed, failed }

/// A download changed state in a way the user should be told about.
class DownloadNotice {
  const DownloadNotice(this.item, this.phase);
  final DownloadItem item;
  final DownloadPhase phase;
}

/// What a WebView2 download event did to the list, so the caller (which keeps
/// a pop-up tab alive while it still has transfers) can count correctly.
enum DownloadEventOutcome {
  /// Unknown download, or one that was already over: nothing changed.
  ignored,

  /// A new item was added.
  started,

  /// Bytes moved (or were reported again) for a download that is still going.
  progressed,

  /// The download is paused. It is **not** over: it can resume.
  paused,

  /// The download is over: completed, failed or cancelled.
  finished,
}

/// WebView2's COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_PAUSED. WebView2
/// reports a paused download as "interrupted" with this reason.
const int kDownloadInterruptUserPaused = 28;

/// How to pause, resume or cancel the downloads one web view started. The
/// paths are the ones in the download events. Each returns whether WebView2
/// accepted the request, and must not throw.
class DownloadControl {
  const DownloadControl({
    required this.owner,
    required this.pause,
    required this.resume,
    required this.cancel,
  });

  /// Whatever owns the downloads (the tab's web view controller). When it goes
  /// away its downloads can no longer be controlled: see
  /// [DownloadService.releaseOwner].
  final Object owner;
  final Future<bool> Function(String path) pause;
  final Future<bool> Function(String path) resume;
  final Future<bool> Function(String path) cancel;
}

class DownloadService {
  DownloadService._();
  static final DownloadService instance = DownloadService._();

  final List<DownloadItem> _items = [];
  final Map<String, DownloadItem> _itemsByPath = {};
  final Map<String, DateTime> _lastCloudSync = {};
  final Map<String, DownloadControl> _controls = {};
  final ValueNotifier<int> activeDownloadsCount = ValueNotifier<int>(0);
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final StreamController<DownloadNotice> _notices =
      StreamController<DownloadNotice>.broadcast();
  int _nextDownloadId = 0;

  /// Started / finished / failed announcements (for the "Downloading ..." and
  /// "Downloaded ..." messages). Progress ticks, pauses and cancels the user
  /// asked for are not announced.
  Stream<DownloadNotice> get notices => _notices.stream;

  List<DownloadItem> get items => List.unmodifiable(_items);

  static const String _kind = 'download';

  /// A download that is still going or paused (not over).
  static bool isLive(DownloadStatus status) =>
      status == DownloadStatus.downloading || status == DownloadStatus.paused;

  /// Initializes the DownloadService: loads download history (signed-in only).
  Future<void> initialize() async {
    await fetchHistoryFromCloud();
  }

  /// Loads download history from the encrypted cloud store. Nothing is kept
  /// on disk; guests only see downloads from the current run.
  Future<void> fetchHistoryFromCloud() async {
    final cloud = AppServices.cloud;
    if (!cloud.isSyncing) return;
    try {
      final rows = await cloud.load(_kind, limit: 100);
      final activeItems = _items.where((item) => isLive(item.status)).toList();
      _items
        ..clear()
        ..addAll(activeItems);
      for (final row in rows) {
        final item = DownloadItem.fromSupabaseMap(row);
        if (item.id.isNotEmpty && !_items.any((e) => e.id == item.id)) {
          _closeStaleRestoredItem(item);
          _items.add(item);
        }
      }
      _items.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      _itemsByPath
        ..clear()
        ..addEntries(
          activeItems
              .where((item) => item.localPath.isNotEmpty)
              .map((item) => MapEntry(item.localPath, item)),
        );
      _updateActiveCount();
      revision.value++;
    } catch (e) {
      debugPrint('DownloadService.fetchHistoryFromCloud error: ${e.runtimeType}');
    }
  }

  /// A record restored from the cloud that says "downloading" or "paused" is
  /// from an earlier run: that transfer died with the app. Show it as stopped
  /// instead of a spinner (or a Pause button) that does nothing.
  void _closeStaleRestoredItem(DownloadItem item) {
    if (isLive(item.status) || item.status == DownloadStatus.queued) {
      item.status = DownloadStatus.failed;
      item.errorMessage = 'Cinder closed before this finished.';
      item.completedAt ??= item.startedAt;
      item.speedBytesPerSec = 0;
    }
  }

  /// Clears in-memory downloads (sign-out). Transfers still going stay.
  void clearMemory() {
    _items.removeWhere((i) => !isLive(i.status));
    _updateActiveCount();
    revision.value++;
  }

  /// Syncs a download's state to the encrypted cloud store.
  Future<void> _syncToCloud(DownloadItem item) async {
    final cloud = AppServices.cloud;
    if (!cloud.isSyncing) return;
    cloud.put(_kind, item.id, item.toSupabaseMap());
  }

  /// Records downloads performed by WebView2, preserving its cookies and
  /// authenticated browser context. [control] says how to pause, resume or
  /// cancel the downloads of the web view that raised [event].
  DownloadEventOutcome handleWebviewDownloadEvent(
    WebviewDownloadEvent event, {
    DownloadControl? control,
  }) {
    final now = DateTime.now();
    final path = event.resultFilePath;
    DownloadItem? item = path.isEmpty ? null : _itemsByPath[path];
    var outcome = DownloadEventOutcome.progressed;

    if (event.kind == WebviewDownloadEventKind.downloadStarted) {
      final filename = _filenameFromPath(path);
      item = DownloadItem(
        id: 'webview_${now.microsecondsSinceEpoch}_${_nextDownloadId++}',
        url: displayUrlForDownload(event.url),
        filename: filename.isEmpty
            ? downloadFilenameFromUrl(event.url)
            : filename,
        localPath: path,
        totalBytes: event.totalBytesToReceive > 0
            ? event.totalBytesToReceive
            : 0,
        status: DownloadStatus.downloading,
      );
      _items.insert(0, item);
      if (path.isNotEmpty) _itemsByPath[path] = item;
      if (control != null) _controls[item.id] = control;
      _lastCloudSync[item.id] = now;
      unawaited(_syncToCloud(item));
      _notices.add(DownloadNotice(item, DownloadPhase.started));
      outcome = DownloadEventOutcome.started;
    } else {
      final shownUrl = displayUrlForDownload(event.url);
      item ??= _items.firstWhereOrNull(
        (candidate) => candidate.url == shownUrl && isLive(candidate.status),
      );
      // Unknown, or already over (finished, or cancelled here): a repeated or
      // late event must not reopen it or announce it twice.
      if (item == null || !isLive(item.status)) {
        return DownloadEventOutcome.ignored;
      }
    }

    if (event.resultFilePath.isNotEmpty) {
      item.localPath = event.resultFilePath;
      _itemsByPath[event.resultFilePath] = item;
    }
    item.downloadedBytes = event.bytesReceived < 0 ? 0 : event.bytesReceived;
    if (event.totalBytesToReceive > 0) {
      item.totalBytes = event.totalBytesToReceive;
    }
    item.updateSpeed(item.downloadedBytes);

    if (event.kind == WebviewDownloadEventKind.downloadCompleted) {
      item.status = DownloadStatus.completed;
      item.completedAt = now;
      item.speedBytesPerSec = 0;
      _lastCloudSync.remove(item.id);
      _controls.remove(item.id);
      unawaited(_syncToCloud(item));
      _notices.add(DownloadNotice(item, DownloadPhase.completed));
      outcome = DownloadEventOutcome.finished;
    } else if (event.kind == WebviewDownloadEventKind.downloadInterrupted) {
      if (event.interruptReason == kDownloadInterruptUserPaused) {
        // Paused is not a failure: the transfer can resume.
        item.status = DownloadStatus.paused;
        item.errorMessage = null;
        item.speedBytesPerSec = 0;
        _lastCloudSync[item.id] = now;
        unawaited(_syncToCloud(item));
        outcome = DownloadEventOutcome.paused;
      } else {
        // Blocked, failed or cancelled: it will not finish, so it must not
        // stay in the "downloading" state (a spinner that never ends).
        final why = describeDownloadInterruption(event.interruptReason);
        item.status = why.cancelled
            ? DownloadStatus.cancelled
            : DownloadStatus.failed;
        item.errorMessage = why.message;
        item.completedAt = now;
        item.speedBytesPerSec = 0;
        _lastCloudSync.remove(item.id);
        _controls.remove(item.id);
        unawaited(_syncToCloud(item));
        // Cancelling is the user's own doing: no "failed" announcement.
        if (!why.cancelled) {
          _notices.add(DownloadNotice(item, DownloadPhase.failed));
        }
        outcome = DownloadEventOutcome.finished;
      }
    } else if (event.kind == WebviewDownloadEventKind.downloadProgress) {
      // A late progress report must not undo a pause: only resume() (or a
      // new start) puts a paused download back to "downloading".
      if (item.status == DownloadStatus.paused) {
        item.speedBytesPerSec = 0;
      } else if (now
              .difference(_lastCloudSync[item.id] ?? DateTime(0))
              .inMilliseconds >=
          1500) {
        _lastCloudSync[item.id] = now;
        unawaited(_syncToCloud(item));
      }
    }

    _updateActiveCount();
    revision.value++;
    return outcome;
  }

  // ----- pause / resume / cancel --------------------------------------------
  //
  // Each returns null on success, or a short sentence for the user. They never
  // throw. The list is updated from what WebView2 then reports, and also right
  // away when it accepted the request, so the buttons answer at once.

  /// Pauses a running download.
  Future<String?> pause(String id) async {
    final item = _itemById(id);
    if (item == null || item.status != DownloadStatus.downloading) {
      return 'That download is not running.';
    }
    final control = _controls[id];
    if (control == null || item.localPath.isEmpty) {
      return 'This download can no longer be paused.';
    }
    final accepted = await _ask(control.pause, item.localPath);
    if (!accepted) {
      return item.status == DownloadStatus.completed
          ? 'That download has already finished.'
          : 'Windows would not pause this download.';
    }
    if (item.status == DownloadStatus.downloading) {
      item.status = DownloadStatus.paused;
      item.errorMessage = null;
      item.speedBytesPerSec = 0;
      _touched(item);
    }
    return null;
  }

  /// Resumes a paused download.
  Future<String?> resume(String id) async {
    final item = _itemById(id);
    if (item == null || item.status != DownloadStatus.paused) {
      return 'That download is not paused.';
    }
    final control = _controls[id];
    if (control == null || item.localPath.isEmpty) {
      return 'This download can no longer be resumed. Cancel it and start it again.';
    }
    final accepted = await _ask(control.resume, item.localPath);
    if (!accepted) {
      return 'This download cannot be resumed. Cancel it and start it again.';
    }
    if (item.status == DownloadStatus.paused) {
      item.status = DownloadStatus.downloading;
      item.errorMessage = null;
      item.resetSpeedTracking();
      _touched(item);
    }
    return null;
  }

  /// Cancels a running or paused download.
  Future<String?> cancel(String id) async {
    final item = _itemById(id);
    if (item == null || !isLive(item.status)) {
      return 'That download is not running.';
    }
    final control = _controls[id];
    if (control == null || item.localPath.isEmpty) {
      return 'This download can no longer be cancelled. You can remove it from the list.';
    }
    final accepted = await _ask(control.cancel, item.localPath);
    if (!accepted) {
      return item.status == DownloadStatus.completed
          ? 'That download has already finished.'
          : 'Windows would not cancel this download.';
    }
    if (isLive(item.status)) _markCancelled(item, 'Cancelled.');
    return null;
  }

  /// How many downloads started by the web view [owner] are still going or
  /// paused. A pop-up tab that only exists to run a download stays open while
  /// this is above zero.
  int liveCountFor(Object owner) {
    var count = 0;
    for (final entry in _controls.entries) {
      if (!identical(entry.value.owner, owner)) continue;
      final item = _itemById(entry.key);
      if (item != null && isLive(item.status)) count++;
    }
    return count;
  }

  /// The web view [owner] is gone (its tab was closed), so the transfers it was
  /// running stopped and nothing more will be reported for them: mark them
  /// stopped instead of leaving a spinner or a Resume button that does nothing.
  void releaseOwner(Object owner) {
    final ids = _controls.entries
        .where((e) => identical(e.value.owner, owner))
        .map((e) => e.key)
        .toList();
    for (final id in ids) {
      _controls.remove(id);
      final item = _itemById(id);
      if (item != null && isLive(item.status)) {
        _markCancelled(item, 'Stopped when its tab was closed.');
      }
    }
  }

  Future<bool> _ask(Future<bool> Function(String) command, String path) async {
    try {
      return await command(path);
    } catch (_) {
      return false;
    }
  }

  void _markCancelled(DownloadItem item, String message) {
    item.status = DownloadStatus.cancelled;
    item.errorMessage = message;
    item.completedAt = DateTime.now();
    item.speedBytesPerSec = 0;
    _lastCloudSync.remove(item.id);
    _controls.remove(item.id);
    _touched(item);
  }

  /// An item changed state here (not through an event): refresh the badge and
  /// the open window, and sync it.
  void _touched(DownloadItem item) {
    unawaited(_syncToCloud(item));
    _updateActiveCount();
    revision.value++;
  }

  DownloadItem? _itemById(String id) =>
      _items.firstWhereOrNull((candidate) => candidate.id == id);

  String _filenameFromPath(String path) {
    if (path.isEmpty) return '';
    return path.split(RegExp(r'[\\/]')).last;
  }

  Future<void> deleteFromHistory(String id) async {
    final item = _items.firstWhereOrNull((candidate) => candidate.id == id);
    _items.removeWhere((i) => i.id == id);
    if (item != null) {
      _itemsByPath.remove(item.localPath);
      _lastCloudSync.remove(item.id);
    }
    _controls.remove(id);
    _updateActiveCount();
    revision.value++;
    AppServices.cloud.remove(_kind, id);
  }

  void _updateActiveCount() {
    activeDownloadsCount.value = _items
        .where((i) => i.status == DownloadStatus.downloading)
        .length;
  }
}
