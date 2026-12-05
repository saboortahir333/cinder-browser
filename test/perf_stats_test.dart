import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/diagnostics/perf_benchmark.dart';
import 'package:saboor_browser/diagnostics/perf_stats.dart';

void main() {
  group('percentile', () {
    test('interpolates between neighbours', () {
      final v = [for (var i = 1; i <= 100; i++) i.toDouble()];
      expect(percentile(v, 50), closeTo(50.5, 1e-9));
      expect(percentile(v, 95), closeTo(95.05, 1e-9));
      expect(percentile(v, 0), 1);
      expect(percentile(v, 100), 100);
    });

    test('handles tiny and empty lists', () {
      expect(percentile(const [], 50).isNaN, isTrue);
      expect(percentile(const [7.0], 99), 7);
    });

    test('clamps out-of-range percentiles', () {
      expect(percentile(const [1.0, 2.0, 3.0], 150), 3);
      expect(percentile(const [1.0, 2.0, 3.0], -5), 1);
    });
  });

  group('summarize', () {
    test('computes the distribution', () {
      final s = summarize([4, 1, 3, 2, 5]);
      expect(s.count, 5);
      expect(s.min, 1);
      expect(s.max, 5);
      expect(s.mean, 3);
      expect(s.p50, 3);
    });

    test('empty summary serialises to nulls, never NaN', () {
      final json = summarize(const <num>[]).toJson();
      expect(json['count'], 0);
      expect(json['p95'], isNull);
      expect(json['mean'], isNull);
    });
  });

  group('percentChange', () {
    test('signed relative change', () {
      expect(percentChange(100, 125), 25);
      expect(percentChange(200, 150), -25);
    });

    test('null when there is nothing to compare', () {
      expect(percentChange(0, 10), isNull);
      expect(percentChange(double.nan, 10), isNull);
    });
  });

  group('PerfBenchmark', () {
    test('alternates shield modes and tallies timeouts', () async {
      final order = <String>[];
      final result = await PerfBenchmark.run(
        urls: const ['https://a.test/', 'https://b.test/'],
        rounds: 2,
        warmup: false,
        load: (url, {required shieldsOn}) async {
          order.add('${Uri.parse(url).host}:${shieldsOn ? 'on' : 'off'}');
          if (url.contains('b.test') && !shieldsOn) return null; // timeout
          return shieldsOn ? 120 : 100;
        },
      );
      // Round 1 runs shields on, round 2 runs shields off first.
      expect(order.take(4), [
        'a.test:on',
        'b.test:on',
        'a.test:off',
        'b.test:off',
      ]);
      expect(order.skip(4).first, 'a.test:off');
      expect(result.summaryFor(shieldsOn: true).p50, 120);
      expect(result.summaryFor(shieldsOn: false).p50, 100);
      expect(result.shieldsCostPercent, 20);
      final bOff = result.cells.firstWhere(
        (c) => c.url.contains('b.test') && !c.shieldsOn,
      );
      expect(bOff.timeouts, 2);
      expect(bOff.samplesMs, isEmpty);
    });

    test('stops when cancelled', () async {
      var calls = 0;
      final result = await PerfBenchmark.run(
        urls: const ['https://a.test/'],
        rounds: 5,
        warmup: false,
        isCancelled: () => calls >= 2,
        load: (url, {required shieldsOn}) async {
          calls++;
          return 50;
        },
      );
      expect(result.cancelled, isTrue);
      expect(calls, 2);
    });

    test('report contains hosts only, never paths or queries', () async {
      final result = await PerfBenchmark.run(
        urls: const ['https://a.test/private/path?token=SECRET'],
        rounds: 1,
        load: (url, {required shieldsOn}) async => 10,
      );
      final text = result.toJson().toString();
      expect(text, contains('a.test'));
      expect(text, isNot(contains('SECRET')));
      expect(text, isNot(contains('/private/path')));
    });

    // The shape of a real run: the first load of each page is slow (cold DNS,
    // TLS, connections) whichever mode runs first; later loads are the same
    // with shields on and off.
    Future<BenchmarkResult> coldThenWarm({required bool warmup}) {
      final seen = <String>{};
      return PerfBenchmark.run(
        urls: const ['https://a.test/', 'https://b.test/'],
        rounds: 3,
        warmup: warmup,
        load: (url, {required shieldsOn}) async {
          final first = seen.add(url);
          if (first) return 1500; // cold, regardless of shields
          return shieldsOn ? 105 : 100; // 5% real cost
        },
      );
    }

    test('a cold first load does not make shields look expensive', () async {
      final biased = await coldThenWarm(warmup: false);
      // Without a warm-up the cold load lands in shields-on and wrecks the
      // comparison for that page: this is the bug that reported +70%.
      final onA = biased.cells.firstWhere(
        (c) => c.url.contains('a.test') && c.shieldsOn,
      );
      expect(onA.samplesMs, contains(1500));

      final fair = await coldThenWarm(warmup: true);
      for (final c in fair.cells) {
        expect(c.samplesMs, hasLength(3));
        expect(c.samplesMs, isNot(contains(1500)), reason: c.url);
      }
      expect(fair.shieldsCostPercent, closeTo(5, 0.001));
      expect(fair.summaryFor(shieldsOn: true).max, 105);
    });

    test('the cold first load is reported on its own', () async {
      final r = await coldThenWarm(warmup: true);
      expect(r.coldLoadMs.values, everyElement(1500));
      expect(r.coldLoadMs, hasLength(2));
      expect(r.coldLoadMedianMs, 1500);
      final json = r.toJson();
      expect(json['coldFirstLoadMs'], {'a.test': 1500, 'b.test': 1500});
    });

    test('shields cost is judged page by page, not by pooled medians', () {
      // A slow page and a fast page: pooled medians would be dominated by the
      // slow page's size; per-page changes are +10% and +50%.
      final slow = BenchmarkCell('https://slow.test/', true)
        ..samplesMs.addAll([1100, 1100, 1100]);
      final slowOff = BenchmarkCell('https://slow.test/', false)
        ..samplesMs.addAll([1000, 1000, 1000]);
      final fast = BenchmarkCell('https://fast.test/', true)
        ..samplesMs.addAll([30, 30, 30]);
      final fastOff = BenchmarkCell('https://fast.test/', false)
        ..samplesMs.addAll([20, 20, 20]);
      final r = BenchmarkResult([
        slow,
        slowOff,
        fast,
        fastOff,
      ], cancelled: false);
      expect(r.shieldsCostPercent, closeTo(30, 0.001)); // median of 10 and 50
    });

    test('a page measured in only one mode is left out of the cost', () {
      final onOnly = BenchmarkCell('https://a.test/', true)
        ..samplesMs.addAll([100]);
      final offEmpty = BenchmarkCell('https://a.test/', false);
      final r = BenchmarkResult([onOnly, offEmpty], cancelled: false);
      expect(r.shieldsCostPercent, isNull);
    });

    test('cancelling during the warm-up stops cleanly', () async {
      var calls = 0;
      final r = await PerfBenchmark.run(
        urls: const ['https://a.test/', 'https://b.test/'],
        isCancelled: () => calls >= 1,
        load: (url, {required shieldsOn}) async {
          calls++;
          return 50;
        },
      );
      expect(r.cancelled, isTrue);
      expect(calls, 1);
      expect(r.cells.every((c) => c.samplesMs.isEmpty), isTrue);
    });
  });
}
