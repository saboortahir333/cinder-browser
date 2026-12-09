import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saboor_browser/main.dart' as app;

/// Drives the real app and records frame cost for common interactions.
/// Run: flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('interaction frame budget', (tester) async {
    final frames = <String, List<double>>{};
    final builds = <String, List<double>>{};
    final rasters = <String, List<double>>{};
    var phase = 'startup';
    final events = <(int, String)>[];
    final longFrames = <(int, double, double)>[];
    void mark(String e) => events.add((Timeline.now, e));
    void onTimings(List<FrameTiming> ts) {
      for (final t in ts) {
        if (t.totalSpan.inMilliseconds > 50) {
          longFrames.add((
            t.timestampInMicroseconds(FramePhase.rasterFinish),
            t.buildDuration.inMicroseconds / 1000,
            t.rasterDuration.inMicroseconds / 1000,
          ));
        }
        (frames[phase] ??= []).add(t.totalSpan.inMicroseconds / 1000);
        (builds[phase] ??= []).add(t.buildDuration.inMicroseconds / 1000);
        (rasters[phase] ??= []).add(t.rasterDuration.inMicroseconds / 1000);
      }
    }

    SchedulerBinding.instance.addTimingsCallback(onTimings);
    mark('app.main');
    await app.main(const []);
    mark('main-returned');
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final times = <String, List<double>>{};
    Future<void> timed(String name, Future<void> Function() body) async {
      phase = name;
      mark(name);
      final sw = Stopwatch()..start();
      await body();
      (times[name] ??= []).add(sw.elapsedMicroseconds / 1000);
    }

    await binding.traceAction(() async {
      final omnibox = find.byType(TextField).first;
      // Typing into the address bar, one key at a time.
      await tester.tap(omnibox);
      await tester.pump(const Duration(milliseconds: 200));
      var text = '';
      for (final c
          in (Platform.environment['CINDER_PERF_QUERY'] ??
                  'wikipedia browser history')
              .split('')) {
        text += c;
        await timed('type-key', () async {
          await tester.enterText(omnibox, text);
          await tester.pump(const Duration(milliseconds: 16));
        });
        await tester.pump(const Duration(milliseconds: 60));
      }
      // Submit.
      await timed('submit-navigation', () async {
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pump(const Duration(milliseconds: 16));
      });
      for (var i = 0; i < 30; i++) {
        if (i == 0) mark('page-loading');
        phase = 'page-loading';
        await tester.pump(const Duration(milliseconds: 100));
      }
      // New tabs.
      for (var i = 0; i < 4; i++) {
        await timed('new-tab', () async {
          await tester.tap(find.byTooltip('New tab').first);
          await tester.pump(const Duration(milliseconds: 16));
        });
        for (var j = 0; j < 15; j++) {
          if (j == 0) mark('tab-settle');
          phase = 'tab-settle';
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      // The menu panel (Ash banner, shadow, scale-in), opened and dismissed.
      for (var i = 0; i < 3; i++) {
        await timed('open-menu', () async {
          await tester.tap(find.byTooltip('Open menu'));
          await tester.pump(const Duration(milliseconds: 16));
        });
        for (var j = 0; j < 10; j++) {
          if (j == 0) mark('menu-open');
          phase = 'menu-open';
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tapAt(const Offset(40, 500));
        for (var j = 0; j < 5; j++) {
          if (j == 0) mark('menu-close');
          phase = 'menu-close';
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      // The home page's menus: a right-click menu on the page, then Customize
      // (the glass menu). The last new tab above is a home page.
      for (var i = 0; i < 3; i++) {
        await timed('open-context-menu', () async {
          await tester.tapAt(
            const Offset(40, 400),
            buttons: kSecondaryMouseButton,
          );
          await tester.pump(const Duration(milliseconds: 16));
        });
        for (var j = 0; j < 8; j++) {
          if (j == 0) mark('context-menu-open');
          phase = 'context-menu-open';
          await tester.pump(const Duration(milliseconds: 100));
        }
        // A tap outside a menu closes it (key events are not mapped on the Windows
        // integration binding). The context menu opened at the left, so tap right.
        await tester.tapAt(const Offset(700, 200));
        for (var j = 0; j < 4; j++) {
          phase = 'context-menu-close';
          await tester.pump(const Duration(milliseconds: 100));
        }
        await timed('open-customize', () async {
          await tester.tap(find.text('Customize'));
          await tester.pump(const Duration(milliseconds: 16));
        });
        for (var j = 0; j < 8; j++) {
          if (j == 0) mark('customize-open');
          phase = 'customize-open';
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tapAt(const Offset(300, 200));
        for (var j = 0; j < 4; j++) {
          phase = 'customize-close';
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
    }, reportKey: 'timeline');
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    for (final f in longFrames) {
      String near = 'before-first-event';
      for (final e in events) {
        if (e.$1 <= f.$1) near = e.$2;
      }
      // ignore: avoid_print
      print(
        'LONGFRAME raster_end=${f.$1} build=${f.$2.toStringAsFixed(0)}ms raster=${f.$3.toStringAsFixed(0)}ms after_event=$near',
      );
    }

    Map<String, Object?> sum(List<double> v) {
      if (v.isEmpty) return {'n': 0};
      final s = [...v]..sort();
      double p(double q) => s[((s.length - 1) * q).round()];
      return {
        'n': s.length,
        'p50': double.parse(p(.5).toStringAsFixed(2)),
        'p95': double.parse(p(.95).toStringAsFixed(2)),
        'max': double.parse(s.last.toStringAsFixed(2)),
        'over16ms': s.where((x) => x > 16.7).length,
      };
    }

    final report = {
      'frames_by_phase': {for (final e in frames.entries) e.key: sum(e.value)},
      'build_by_phase': {for (final e in builds.entries) e.key: sum(e.value)},
      'raster_by_phase': {for (final e in rasters.entries) e.key: sum(e.value)},
      'interaction_ms': {for (final e in times.entries) e.key: sum(e.value)},
    };
    final out =
        Platform.environment['CINDER_PERF_OUT'] ?? 'build/perf_drive.json';
    File(
      out,
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
    // ignore: avoid_print
    print('PERF_REPORT ${jsonEncode(report)}');
  });
}
