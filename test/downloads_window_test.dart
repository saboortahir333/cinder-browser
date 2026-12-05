import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/ui/downloads/downloads_window.dart';

final _now = DateTime(2026, 12, 3, 14);

DownloadItem _item(
  String name, {
  DownloadStatus status = DownloadStatus.completed,
  int total = 5 * 1024 * 1024,
  int done = 0,
  double speed = 0,
  String? error,
  DateTime? at,
  String url = 'https://files.example.com/x/file',
}) => DownloadItem(
  id: name,
  url: url,
  filename: name,
  status: status,
  totalBytes: total,
  downloadedBytes: done,
  errorMessage: error,
  startedAt: at ?? DateTime(2026, 12, 3, 9, 5),
)..speedBytesPerSec = speed;

class _Harness {
  _Harness(this.items);

  final List<DownloadItem> items;
  final revision = ValueNotifier<int>(0);
  final removed = <String>[];
  var cleared = 0;
  var newRequested = 0;
  var closed = 0;
  final opened = <String>[];
  final revealed = <String>[];
  final paused = <String>[];
  final resumed = <String>[];
  final cancelled = <String>[];
  String? openProblem;
  String? pauseProblem;

  /// When set, onPause waits for it (to test double taps).
  Completer<void>? pauseGate;

  Widget app(BrowserPalette palette) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 900,
          height: 680,
          child: DownloadsPanel(
            palette: palette,
            revision: revision,
            items: () => items,
            clock: () => _now,
            onRemove: (i) async {
              removed.add(i.id);
              items.remove(i);
              revision.value++;
            },
            onClearFinished: () async {
              cleared++;
              items.removeWhere(
                (i) =>
                    i.status != DownloadStatus.downloading &&
                    i.status != DownloadStatus.paused,
              );
              revision.value++;
            },
            onNewDownload: () => newRequested++,
            onOpen: (i) async {
              opened.add(i.id);
              return openProblem;
            },
            onReveal: (i) async {
              revealed.add(i.id);
              return null;
            },
            onPause: (i) async {
              paused.add(i.id);
              await pauseGate?.future;
              return pauseProblem;
            },
            onResume: (i) async {
              resumed.add(i.id);
              return null;
            },
            onCancel: (i) async {
              cancelled.add(i.id);
              return null;
            },
            onClose: () => closed++,
          ),
        ),
      ),
    ),
  );
}

Future<void> _show(
  WidgetTester tester,
  _Harness h, {
  BrowserPalette? palette,
}) async {
  tester.view.physicalSize = const Size(1100, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(h.app(palette ?? kPalettes[1]));
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  List<DownloadItem> sample() => [
    _item(
      'movie.mp4',
      status: DownloadStatus.downloading,
      total: 100 * 1024 * 1024,
      done: 50 * 1024 * 1024,
      speed: 2 * 1024 * 1024,
    ),
    _item('book.pdf'),
    _item('broken.zip', status: DownloadStatus.failed, error: 'The disk is full.'),
  ];

  testWidgets('shows live progress, speed, time left and the summary', (
    tester,
  ) async {
    await _show(tester, _Harness(sample()));
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('1 downloading · 2.0 MB/s'), findsOneWidget);
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.textContaining('50.0 MB of 100 MB'), findsOneWidget);
    expect(find.textContaining('25 s left'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
  });

  testWidgets('a finished file offers open, show, copy and remove', (
    tester,
  ) async {
    final h = _Harness([_item('book.pdf')]);
    await _show(tester, h);
    expect(find.byTooltip('Open file'), findsOneWidget);
    expect(find.byTooltip('Show in folder'), findsOneWidget);
    expect(find.byTooltip('Copy link'), findsOneWidget);
    expect(find.byTooltip('Remove from list'), findsOneWidget);
    expect(find.textContaining('files.example.com'), findsOneWidget);

    await tester.tap(find.byTooltip('Open file'));
    await tester.pump();
    await tester.tap(find.byTooltip('Show in folder'));
    await tester.pump();
    expect(h.opened, ['book.pdf']);
    expect(h.revealed, ['book.pdf']);
  });

  testWidgets('a problem opening a file is shown in the window', (
    tester,
  ) async {
    final h = _Harness([_item('book.pdf')])
      ..openProblem = 'That file is no longer there.';
    await _show(tester, h);
    await tester.tap(find.byTooltip('Open file'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('That file is no longer there.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4)); // and goes away again
    expect(find.text('That file is no longer there.'), findsNothing);
  });

  testWidgets('failed downloads say why, and have no open button', (
    tester,
  ) async {
    await _show(
      tester,
      _Harness([
        _item('broken.zip', status: DownloadStatus.failed, error: 'The disk is full.'),
      ]),
    );
    expect(find.text('The disk is full.'), findsOneWidget);
    expect(find.byTooltip('Open file'), findsNothing);
    expect(find.byTooltip('Remove from list'), findsOneWidget);
  });

  testWidgets('copying the link puts the address on the clipboard', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _show(tester, _Harness([_item('book.pdf')]));
    await tester.tap(find.byTooltip('Copy link'));
    await tester.pump();
    expect(copied, 'https://files.example.com/x/file');
    expect(find.byTooltip('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byTooltip('Copy link'), findsOneWidget);
  });

  testWidgets('a file made by the page has no link to copy', (tester) async {
    await _show(
      tester,
      _Harness([_item('page.txt', url: 'blob:https://x.test/abc')]),
    );
    expect(find.byTooltip('Copy link'), findsNothing);
    expect(find.textContaining('This page'), findsOneWidget);
  });

  testWidgets('the tabs filter the list and show counts', (tester) async {
    await _show(tester, _Harness(sample()));
    expect(find.bySemanticsLabel('All, 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Failed, 1'), findsOneWidget);

    await tester.tap(find.text('Failed'));
    await tester.pump();
    expect(find.text('broken.zip'), findsOneWidget);
    expect(find.text('movie.mp4'), findsNothing);
    expect(find.text('book.pdf'), findsNothing);

    await tester.tap(find.text('Completed'));
    await tester.pump();
    expect(find.text('book.pdf'), findsOneWidget);
    expect(find.text('broken.zip'), findsNothing);
  });

  testWidgets('search narrows the list, and an empty result can be cleared', (
    tester,
  ) async {
    await _show(tester, _Harness(sample()));
    await tester.enterText(find.byType(TextField), 'zip');
    await tester.pump();
    expect(find.text('broken.zip'), findsOneWidget);
    expect(find.text('book.pdf'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing-matches');
    await tester.pump();
    expect(find.text('No downloads match'), findsOneWidget);
    await tester.tap(find.text('Clear search and filters'));
    await tester.pump();
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('book.pdf'), findsOneWidget);
  });

  testWidgets('removing a download updates the list', (tester) async {
    final h = _Harness([_item('a.pdf'), _item('b.pdf')]);
    await _show(tester, h);
    await tester.tap(find.byTooltip('Remove from list').first);
    await tester.pump();
    expect(h.removed, hasLength(1));
    expect(find.byTooltip('Remove from list'), findsOneWidget);
  });

  testWidgets('Clear finished keeps what is still downloading', (tester) async {
    final h = _Harness(sample());
    await _show(tester, h);
    await tester.tap(find.text('Clear finished'));
    await tester.pump();
    expect(h.cleared, 1);
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('book.pdf'), findsNothing);
    expect(find.text('broken.zip'), findsNothing);
  });

  testWidgets('Clear finished is off when nothing has finished', (tester) async {
    await _show(
      tester,
      _Harness([
        _item('movie.mp4', status: DownloadStatus.downloading, done: 10, speed: 5),
      ]),
    );
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Clear finished'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('the empty state invites a first download', (tester) async {
    final h = _Harness([]);
    await _show(tester, h);
    expect(find.text('No downloads yet'), findsOneWidget);
    expect(find.text('Nothing downloaded yet'), findsOneWidget);
    await tester.tap(find.text('Download from a link'));
    expect(h.newRequested, 1);
  });

  testWidgets('new items appear live', (tester) async {
    final h = _Harness([]);
    await _show(tester, h);
    h.items.add(_item('fresh.png'));
    h.revision.value++;
    await tester.pump();
    expect(find.text('fresh.png'), findsOneWidget);
    expect(find.text('No downloads yet'), findsNothing);
  });

  testWidgets('sections: today, yesterday and older', (tester) async {
    await _show(
      tester,
      _Harness([
        _item('t.pdf'),
        _item('y.pdf', at: DateTime(2026, 12, 2, 20)),
        _item('o.pdf', at: DateTime(2026, 9, 1)),
      ]),
    );
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('OLDER'), findsOneWidget);
  });

  testWidgets('close and new download buttons call back', (tester) async {
    final h = _Harness(sample());
    await _show(tester, h);
    await tester.tap(find.byTooltip('Close'));
    await tester.tap(find.text('New download'));
    expect(h.closed, 1);
    expect(h.newRequested, 1);
  });

  group('pause, resume and cancel', () {
    DownloadItem running() => _item(
      'movie.mp4',
      status: DownloadStatus.downloading,
      total: 100 * 1024 * 1024,
      done: 50 * 1024 * 1024,
      speed: 2 * 1024 * 1024,
    );
    DownloadItem pausedItem({int total = 100 * 1024 * 1024}) => _item(
      'movie.mp4',
      status: DownloadStatus.paused,
      total: total,
      done: 30 * 1024 * 1024,
    );

    testWidgets('a running download offers Pause and Cancel, not Resume', (
      tester,
    ) async {
      await _show(tester, _Harness([running()]));
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Cancel download'), findsOneWidget);
      expect(find.byTooltip('Resume'), findsNothing);
      // The old placeholder is gone, and it cannot be deleted while running.
      expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
      expect(find.byTooltip('Remove from list'), findsNothing);
    });

    testWidgets('Pause and Cancel call back with that download', (
      tester,
    ) async {
      final h = _Harness([running()]);
      await _show(tester, h);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(h.paused, ['movie.mp4']);
      await tester.tap(find.byTooltip('Cancel download'));
      await tester.pump();
      expect(h.cancelled, ['movie.mp4']);
    });

    testWidgets('a paused download shows Resume and Cancel, and says paused', (
      tester,
    ) async {
      final h = _Harness([pausedItem()]);
      await _show(tester, h);
      expect(find.byTooltip('Resume'), findsOneWidget);
      expect(find.byTooltip('Cancel download'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsNothing);
      expect(find.textContaining('Paused'), findsWidgets);
      expect(find.textContaining('30.0 MB of 100 MB'), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      // No speed or time left while paused.
      expect(find.textContaining('left'), findsNothing);
      expect(find.textContaining('/s'), findsNothing);

      await tester.tap(find.byTooltip('Resume'));
      await tester.pump();
      expect(h.resumed, ['movie.mp4']);
    });

    testWidgets('the summary counts running and paused transfers', (
      tester,
    ) async {
      final p = pausedItem();
      await _show(
        tester,
        _Harness([
          running(),
          _item(
            'second.iso',
            status: DownloadStatus.paused,
            total: 10,
            done: 1,
          ),
          p,
        ]),
      );
      expect(find.text('1 downloading · 2.0 MB/s · 2 paused'), findsOneWidget);
    });

    testWidgets('only paused transfers: the summary says so', (tester) async {
      await _show(tester, _Harness([pausedItem()]));
      expect(find.text('1 paused'), findsOneWidget);
    });

    testWidgets('a paused download of unknown size renders (no bar animation)', (
      tester,
    ) async {
      await _show(tester, _Harness([pausedItem(total: 0)]));
      expect(tester.takeException(), isNull);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('Paused'), findsWidgets);
    });

    testWidgets('a problem from Pause is shown in the window', (tester) async {
      final h = _Harness([running()])
        ..pauseProblem = 'Windows would not pause this download.';
      await _show(tester, h);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Windows would not pause this download.'), findsOneWidget);
    });

    testWidgets('a second tap while a request is pending is ignored', (
      tester,
    ) async {
      final gate = Completer<void>();
      final h = _Harness([running()])..pauseGate = gate;
      await _show(tester, h);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(h.paused, hasLength(1));

      gate.complete();
      await tester.pump();
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(h.paused, hasLength(2)); // answered, so usable again
    });

    testWidgets('Clear finished keeps paused transfers', (tester) async {
      final h = _Harness([pausedItem(), _item('book.pdf')]);
      await _show(tester, h);
      await tester.tap(find.text('Clear finished'));
      await tester.pump();
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(find.text('book.pdf'), findsNothing);
    });

    testWidgets('the Active tab counts and shows paused transfers', (
      tester,
    ) async {
      await _show(tester, _Harness([pausedItem(), _item('book.pdf')]));
      expect(find.bySemanticsLabel('Active, 1'), findsOneWidget);
      await tester.tap(find.text('Active'));
      await tester.pump();
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(find.text('book.pdf'), findsNothing);
    });

    testWidgets('a cancelled download has no Pause, Resume or Cancel', (
      tester,
    ) async {
      await _show(
        tester,
        _Harness([_item('gone.zip', status: DownloadStatus.cancelled)]),
      );
      expect(find.byTooltip('Pause'), findsNothing);
      expect(find.byTooltip('Resume'), findsNothing);
      expect(find.byTooltip('Cancel download'), findsNothing);
      expect(find.byTooltip('Remove from list'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testWidgets('screen readers hear "paused at 30 percent"', (tester) async {
      await _show(tester, _Harness([pausedItem()]));
      expect(
        find.bySemanticsLabel(RegExp(r'movie\.mp4, paused at 30 percent')),
        findsOneWidget,
      );
    });
  });

  testWidgets('renders in every theme, glass and solid, without errors', (
    tester,
  ) async {
    for (final palette in [...kPalettes, kPrivatePalette]) {
      final h = _Harness(sample());
      await _show(tester, h, palette: palette);
      expect(find.text('Downloads'), findsOneWidget, reason: palette.id);
      expect(tester.takeException(), isNull, reason: palette.id);
    }
  });
}
