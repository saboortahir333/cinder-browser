import 'package:saboor_browser/diagnostics/perf_stats.dart';

/// Loads [url] once with request shielding forced on or off, and returns the
/// time to load in milliseconds, or null if it did not finish in time.
typedef BenchmarkLoad =
    Future<int?> Function(String url, {required bool shieldsOn});

/// Sites used by the built-in benchmark: small, stable, public pages that
/// cover plain HTML, a heavier content site and an ad/tracker-rich page.
const List<String> kBenchmarkUrls = [
  'https://example.com/',
  'https://en.wikipedia.org/wiki/Web_browser',
  'https://news.ycombinator.com/',
  'https://www.bbc.com/news',
];

class BenchmarkCell {
  BenchmarkCell(this.url, this.shieldsOn);

  final String url;
  final bool shieldsOn;
  final List<int> samplesMs = [];
  int timeouts = 0;

  Map<String, Object?> toJson() => {
    // Host only: no path or query in the report.
    'host': Uri.tryParse(url)?.host ?? '',
    'shieldsOn': shieldsOn,
    'samplesMs': samplesMs,
    'timeouts': timeouts,
    'medianMs': summarize(samplesMs).p50.isNaN
        ? null
        : summarize(samplesMs).p50,
  };
}

class BenchmarkResult {
  BenchmarkResult(
    this.cells, {
    required this.cancelled,
    this.coldLoadMs = const {},
  });

  final List<BenchmarkCell> cells;
  final bool cancelled;

  /// The first, cold load of each page (DNS, TLS and connections not yet
  /// warm), by page URL. Measured before the timed rounds and kept out of
  /// every other figure here, because it says nothing about shields.
  final Map<String, int> coldLoadMs;

  StatSummary summaryFor({required bool shieldsOn}) => summarize([
    for (final c in cells)
      if (c.shieldsOn == shieldsOn) ...c.samplesMs,
  ]);

  /// Median first-load time over all pages, or null if not measured.
  double? get coldLoadMedianMs {
    if (coldLoadMs.isEmpty) return null;
    return summarize(coldLoadMs.values.toList()).p50;
  }

  /// Positive = shields made pages slower, negative = faster.
  ///
  /// Compared page by page (that page's median with shields on against its
  /// median with them off) and then the median of those changes, so a single
  /// slow site or one odd load cannot decide the answer.
  double? get shieldsCostPercent {
    final changes = <double>[];
    for (final on in cells.where((c) => c.shieldsOn)) {
      final off = cells.firstWhere(
        (c) => !c.shieldsOn && c.url == on.url,
        orElse: () => BenchmarkCell(on.url, false),
      );
      if (on.samplesMs.isEmpty || off.samplesMs.isEmpty) continue;
      final change = percentChange(
        summarize(off.samplesMs).p50,
        summarize(on.samplesMs).p50,
      );
      if (change != null) changes.add(change);
    }
    if (changes.isEmpty) return null;
    return summarize(changes).p50;
  }

  Map<String, Object?> toJson() => {
    'cancelled': cancelled,
    'shieldsOnMs': summaryFor(shieldsOn: true).toJson(),
    'shieldsOffMs': summaryFor(shieldsOn: false).toJson(),
    // Median of the per-page changes (see [shieldsCostPercent]).
    'shieldsCostPercent': shieldsCostPercent,
    // Hosts only: no path or query in the report.
    'coldFirstLoadMs': {
      for (final e in coldLoadMs.entries)
        Uri.tryParse(e.key)?.host ?? '': e.value,
    },
    'cells': [for (final c in cells) c.toJson()],
  };
}

/// Measures page-load time with shields on and off.
///
/// Before the timed rounds every page is loaded once with shields on and once
/// with them off (the [warmup]) and those loads are discarded from the
/// comparison. Without that, whichever mode runs first pays for cold DNS, TLS
/// and connections and looks far slower: a real run showed 566-1599 ms for the
/// first shields-on loads and 24-314 ms for every later one, which made
/// shields appear to cost 70% when per-page medians differed by under 5%.
/// The first load is kept separately as [BenchmarkResult.coldLoadMs].
///
/// Rounds then alternate on/off so slow-network drift hits both modes equally.
/// The caller is responsible for disabling the HTTP cache for the duration, so
/// no load is served from cache.
class PerfBenchmark {
  static Future<BenchmarkResult> run({
    required List<String> urls,
    required BenchmarkLoad load,
    int rounds = 3,
    bool warmup = true,
    void Function(String status)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final cells = <BenchmarkCell>[
      for (final u in urls) ...[
        BenchmarkCell(u, true),
        BenchmarkCell(u, false),
      ],
    ];
    BenchmarkCell cell(String url, bool on) =>
        cells.firstWhere((c) => c.url == url && c.shieldsOn == on);

    var cancelled = false;
    final cold = <String, int>{};
    if (warmup) {
      for (final url in urls) {
        if (cancelled) break;
        final host = Uri.tryParse(url)?.host ?? url;
        for (final on in const [true, false]) {
          if (isCancelled?.call() ?? false) {
            cancelled = true;
            break;
          }
          onProgress?.call('Warming up: $host');
          final ms = await load(url, shieldsOn: on);
          // The very first load of a page is the cold one.
          if (on && ms != null) cold[url] = ms;
        }
      }
    }

    for (var round = 1; round <= rounds && !cancelled; round++) {
      for (final on
          in round.isOdd ? const [true, false] : const [false, true]) {
        for (final url in urls) {
          if (isCancelled?.call() ?? false) {
            cancelled = true;
            break;
          }
          final host = Uri.tryParse(url)?.host ?? url;
          onProgress?.call(
            'Round $round/$rounds: $host, shields ${on ? 'on' : 'off'}',
          );
          final ms = await load(url, shieldsOn: on);
          final c = cell(url, on);
          if (ms == null) {
            c.timeouts++;
          } else {
            c.samplesMs.add(ms);
          }
        }
        if (cancelled) break;
      }
    }
    return BenchmarkResult(cells, cancelled: cancelled, coldLoadMs: cold);
  }
}
