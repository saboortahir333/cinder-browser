import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/utils/download_format.dart';

DownloadItem item(
  String name, {
  DownloadStatus status = DownloadStatus.completed,
  DateTime? at,
  String url = 'https://files.example.com/a/b',
}) => DownloadItem(
  id: name,
  url: url,
  filename: name,
  status: status,
  startedAt: at ?? DateTime(2026, 12, 3, 10),
);

void main() {
  group('sizes and speeds', () {
    test('formatFileSize picks the unit and keeps it short', () {
      expect(formatFileSize(0), '0 B');
      expect(formatFileSize(980), '980 B');
      expect(formatFileSize(1024), '1.0 KB');
      expect(formatFileSize(4300), '4.2 KB');
      expect(formatFileSize(5 * 1024 * 1024), '5.0 MB');
      expect(formatFileSize(128 * 1024 * 1024), '128 MB');
      expect(formatFileSize(1.4 * 1024 * 1024 * 1024), '1.4 GB');
      expect(formatFileSize(-5), '0 B');
      expect(formatFileSize(double.nan), '0 B');
    });

    test('formatSpeed adds /s', () {
      expect(formatSpeed(2.1 * 1024 * 1024), '2.1 MB/s');
    });
  });

  group('time left', () {
    String? eta(int done, int total, double speed) => formatEta(
      downloadedBytes: done,
      totalBytes: total,
      bytesPerSecond: speed,
    );

    test('is unknown without a size or a speed', () {
      expect(eta(0, 0, 1000), isNull);
      expect(eta(0, 1000, 0), isNull);
      expect(eta(1000, 1000, 500), isNull);
    });

    test('reads naturally from seconds to hours', () {
      expect(eta(0, 1000, 1000), 'a few seconds left');
      expect(eta(0, 30000, 1000), '30 s left');
      expect(eta(0, 90000, 1000), '2 min left');
      expect(eta(0, 3600 * 1000, 1000), '1 h left');
      expect(eta(0, 5400 * 1000, 1000), '1 h 30 min left');
    });
  });

  group('dates', () {
    test('clock time uses 12 hours', () {
      expect(formatClock(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(formatClock(DateTime(2026, 1, 1, 12, 0)), '12:00 PM');
      expect(formatClock(DateTime(2026, 1, 1, 15, 30)), '3:30 PM');
    });

    test('day names', () {
      expect(formatDay(DateTime(2026, 12, 3)), 'Dec 3');
    });

    test('sections are by calendar day, not by 24 hours', () {
      final now = DateTime(2026, 12, 3, 0, 30); // just after midnight
      expect(dayOf(DateTime(2026, 12, 3, 0, 5), now), DownloadDay.today);
      expect(dayOf(DateTime(2026, 12, 2, 23, 55), now), DownloadDay.yesterday);
      expect(dayOf(DateTime(2026, 11, 30), now), DownloadDay.thisWeek);
      expect(dayOf(DateTime(2026, 11, 26), now), DownloadDay.earlier);
      // A clock set back never lands before "today".
      expect(dayOf(DateTime(2026, 12, 4), now), DownloadDay.today);
    });

    test('grouping is newest first and skips empty sections', () {
      final now = DateTime(2026, 12, 3, 12);
      final groups = groupByDay([
        item('old.zip', at: DateTime(2026, 10, 1)),
        item('a.pdf', at: DateTime(2026, 12, 3, 9)),
        item('b.pdf', at: DateTime(2026, 12, 3, 11)),
      ], now);
      expect(groups.map((g) => g.$1), [DownloadDay.today, DownloadDay.earlier]);
      expect(groups.first.$2.map((i) => i.filename), ['b.pdf', 'a.pdf']);
      expect(dayTitle(DownloadDay.thisWeek), 'Earlier this week');
    });
  });

  group('file kinds', () {
    test('extension is lower-case and without the dot', () {
      expect(fileExtension('Photo.JPG'), 'jpg');
      expect(fileExtension('archive.tar.gz'), 'gz');
      expect(fileExtension('README'), '');
      expect(fileExtension('.gitignore'), '');
      expect(fileExtension('trailing.'), '');
    });

    test('kinds', () {
      expect(categoryFor('a.png'), DownloadCategory.image);
      expect(categoryFor('a.MP4'), DownloadCategory.video);
      expect(categoryFor('a.flac'), DownloadCategory.audio);
      expect(categoryFor('a.7z'), DownloadCategory.archive);
      expect(categoryFor('a.pdf'), DownloadCategory.document);
      expect(categoryFor('setup.exe'), DownloadCategory.app);
      expect(categoryFor('a.weird'), DownloadCategory.other);
      expect(categoryFor('noext'), DownloadCategory.other);
    });
  });

  group('filters and search', () {
    final items = [
      item('movie.mp4', status: DownloadStatus.downloading),
      item('book.pdf'),
      item('broken.zip', status: DownloadStatus.failed),
      item('stopped.iso', status: DownloadStatus.cancelled),
      item('wait.bin', status: DownloadStatus.queued),
    ];

    test('each tab holds the right items', () {
      List<String> names(DownloadFilter f) =>
          filterDownloads(items, filter: f).map((i) => i.filename).toList();
      expect(names(DownloadFilter.all), hasLength(5));
      expect(names(DownloadFilter.active), ['movie.mp4', 'wait.bin']);
      expect(names(DownloadFilter.completed), ['book.pdf']);
      expect(names(DownloadFilter.failed), ['broken.zip', 'stopped.iso']);
    });

    test('counts match the tabs', () {
      final c = countByFilter(items);
      expect(c[DownloadFilter.all], 5);
      expect(c[DownloadFilter.active], 2);
      expect(c[DownloadFilter.completed], 1);
      expect(c[DownloadFilter.failed], 2);
    });

    test('search looks at the name and the address, ignoring case', () {
      expect(filterDownloads(items, query: 'MOVIE').single.filename, 'movie.mp4');
      expect(filterDownloads(items, query: '  ').length, 5);
      expect(filterDownloads(items, query: 'example.com').length, 5);
      expect(filterDownloads(items, query: 'nothing-like-this'), isEmpty);
    });

    test('search and tab combine', () {
      final r = filterDownloads(
        items,
        filter: DownloadFilter.failed,
        query: 'zip',
      );
      expect(r.single.filename, 'broken.zip');
    });
  });

  group('addresses', () {
    test('source host drops www and handles page-made files', () {
      expect(sourceHost('https://www.example.com/f.zip'), 'example.com');
      expect(sourceHost('blob:https://x.test/uuid'), 'This page');
      expect(sourceHost('data:text/plain,hi'), 'This page');
      expect(sourceHost(''), '');
    });

    test('only real web addresses can be copied as a link', () {
      expect(isCopyableLink('https://example.com/f.zip'), isTrue);
      expect(isCopyableLink('http://example.com/f.zip'), isTrue);
      expect(isCopyableLink('blob:https://x.test/uuid'), isFalse);
      expect(isCopyableLink('data:text/plain,hi'), isFalse);
      expect(isCopyableLink('file:///C:/a.zip'), isFalse);
      expect(isCopyableLink(''), isFalse);
    });
  });
}
