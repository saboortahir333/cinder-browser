import 'package:saboor_browser/models/download_item.dart';

/// Wording, grouping and filtering for the Downloads window. Pure functions so
/// every rule is covered by tests.

/// "980 B", "4.2 KB", "128 MB", "1.4 GB".
String formatFileSize(num bytes) {
  if (bytes.isNaN || bytes < 0) return '0 B';
  if (bytes < 1024) return '${bytes.round()} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

/// "2.1 MB/s".
String formatSpeed(double bytesPerSecond) =>
    '${formatFileSize(bytesPerSecond)}/s';

/// Time left, or null when it cannot be known yet.
String? formatEta({
  required int downloadedBytes,
  required int totalBytes,
  required double bytesPerSecond,
}) {
  if (totalBytes <= 0 || bytesPerSecond < 1) return null;
  final remaining = totalBytes - downloadedBytes;
  if (remaining <= 0) return null;
  final seconds = (remaining / bytesPerSecond).ceil();
  if (seconds < 5) return 'a few seconds left';
  if (seconds < 60) return '$seconds s left';
  final minutes = (seconds / 60).ceil();
  if (minutes < 60) return '$minutes min left';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h left' : '$hours h $rest min left';
}

/// Clock time such as "3:05 PM".
String formatClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Dec 3".
String formatDay(DateTime t) => '${_months[t.month - 1]} ${t.day}';

/// What kind of file this is, for the icon and colour.
enum DownloadCategory { image, video, audio, archive, document, app, other }

const _extensions = <DownloadCategory, Set<String>>{
  DownloadCategory.image: {
    'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg', 'ico', 'avif', 'heic',
    'tif', 'tiff',
  },
  DownloadCategory.video: {'mp4', 'mkv', 'webm', 'avi', 'mov', 'wmv', 'flv', 'm4v'},
  DownloadCategory.audio: {'mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a', 'opus', 'wma'},
  DownloadCategory.archive: {'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz', 'tgz', 'iso'},
  DownloadCategory.document: {
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf', 'odt',
    'ods', 'csv', 'md', 'epub',
  },
  DownloadCategory.app: {
    'exe', 'msi', 'msix', 'appx', 'apk', 'dmg', 'pkg', 'deb', 'bat', 'cmd',
    'ps1', 'jar',
  },
};

/// Lower-case extension of [filename] without the dot, or '' if none.
String fileExtension(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot <= 0 || dot == filename.length - 1) return '';
  return filename.substring(dot + 1).toLowerCase();
}

DownloadCategory categoryFor(String filename) {
  final ext = fileExtension(filename);
  for (final entry in _extensions.entries) {
    if (entry.value.contains(ext)) return entry.key;
  }
  return DownloadCategory.other;
}

/// The tabs above the list.
enum DownloadFilter { all, active, completed, failed }

bool _isActive(DownloadItem i) =>
    i.status == DownloadStatus.downloading ||
    i.status == DownloadStatus.queued ||
    i.status == DownloadStatus.paused;

bool _isFailed(DownloadItem i) =>
    i.status == DownloadStatus.failed || i.status == DownloadStatus.cancelled;

bool matchesFilter(DownloadItem item, DownloadFilter filter) {
  switch (filter) {
    case DownloadFilter.all:
      return true;
    case DownloadFilter.active:
      return _isActive(item);
    case DownloadFilter.completed:
      return item.status == DownloadStatus.completed;
    case DownloadFilter.failed:
      return _isFailed(item);
  }
}

/// Items for a filter tab and search text (file name or address), in order.
List<DownloadItem> filterDownloads(
  List<DownloadItem> items, {
  DownloadFilter filter = DownloadFilter.all,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final i in items)
      if (matchesFilter(i, filter) &&
          (q.isEmpty ||
              i.filename.toLowerCase().contains(q) ||
              i.url.toLowerCase().contains(q)))
        i,
  ];
}

Map<DownloadFilter, int> countByFilter(List<DownloadItem> items) => {
  for (final f in DownloadFilter.values)
    f: items.where((i) => matchesFilter(i, f)).length,
};

/// Section titles of the list.
enum DownloadDay { today, yesterday, thisWeek, earlier }

String dayTitle(DownloadDay d) => switch (d) {
  DownloadDay.today => 'Today',
  DownloadDay.yesterday => 'Yesterday',
  DownloadDay.thisWeek => 'Earlier this week',
  DownloadDay.earlier => 'Older',
};

/// Which section a download started at [when] belongs to, by calendar day.
DownloadDay dayOf(DateTime when, DateTime now) {
  final a = DateTime(when.year, when.month, when.day);
  final b = DateTime(now.year, now.month, now.day);
  final days = b.difference(a).inDays;
  if (days <= 0) return DownloadDay.today; // also a clock set in the past
  if (days == 1) return DownloadDay.yesterday;
  if (days < 7) return DownloadDay.thisWeek;
  return DownloadDay.earlier;
}

/// Items grouped by day, newest first, empty sections left out.
List<(DownloadDay, List<DownloadItem>)> groupByDay(
  List<DownloadItem> items,
  DateTime now,
) {
  final sorted = [...items]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  final out = <(DownloadDay, List<DownloadItem>)>[];
  for (final day in DownloadDay.values) {
    final inDay = [
      for (final i in sorted)
        if (dayOf(i.startedAt, now) == day) i,
    ];
    if (inDay.isNotEmpty) out.add((day, inDay));
  }
  return out;
}

/// The site a download came from, for the second line ("example.com").
String sourceHost(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null && uri.host.isNotEmpty) {
    return uri.host.replaceFirst(RegExp(r'^www\.'), '');
  }
  if (url.startsWith('blob:')) return 'This page';
  if (url.startsWith('data:')) return 'This page';
  return '';
}

/// Whether the address is worth offering "Copy link" for.
bool isCopyableLink(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
