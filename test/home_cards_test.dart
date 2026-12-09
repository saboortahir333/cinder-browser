import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/browser/session_model.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/ui/start/cards/bookmarks_card.dart';
import 'package:saboor_browser/ui/start/cards/downloads_card.dart';
import 'package:saboor_browser/ui/start/cards/home_card.dart';
import 'package:saboor_browser/ui/start/cards/home_card_prefs.dart';
import 'package:saboor_browser/ui/start/cards/privacy_card.dart';
import 'package:saboor_browser/ui/start/cards/recently_closed_card.dart';

class _MemStore implements HomeCardStore {
  final map = <String, bool>{};
  @override
  Future<bool?> getBool(String key) async => map[key];
  @override
  Future<void> setBool(String key, bool value) async => map[key] = value;
}

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 320, child: child)),
  ),
);

void main() {
  group('HomeCardPrefs', () {
    test('every card defaults to on', () {
      final prefs = HomeCardPrefs(store: _MemStore());
      for (final id in HomeCardId.values) {
        expect(prefs.isOn(id), isTrue, reason: id.name);
      }
    });

    test('setOn persists under home.card.<id> and notifies', () async {
      final store = _MemStore();
      final prefs = HomeCardPrefs(store: store);
      var notified = 0;
      prefs.addListener(() => notified++);
      await prefs.setOn(HomeCardId.privacy, false);
      expect(prefs.isOn(HomeCardId.privacy), isFalse);
      expect(store.map['home.card.privacy'], isFalse);
      expect(notified, 1);
    });

    test('load restores a saved off value and leaves the rest on', () async {
      final store = _MemStore()..map['home.card.downloads'] = false;
      final prefs = HomeCardPrefs(store: store);
      await prefs.load();
      expect(prefs.isOn(HomeCardId.downloads), isFalse);
      expect(prefs.isOn(HomeCardId.bookmarks), isTrue);
    });
  });

  group('HomeCard', () {
    testWidgets(
      'shows its title and a menu whose Hide this card item calls onHide',
      (tester) async {
        var hidden = 0;
        await tester.pumpWidget(
          _host(
            HomeCard(
              title: 'Privacy',
              onHide: () => hidden++,
              child: const Text('card body'),
            ),
          ),
        );
        expect(find.text('Privacy'), findsOneWidget);
        expect(find.text('card body'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.more_horiz_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hide this card'));
        await tester.pumpAndSettle();
        expect(hidden, 1);
      },
    );

    testWidgets(
      'a card action runs its callback and onHide stays out when not given',
      (tester) async {
        var ran = 0;
        await tester.pumpWidget(
          _host(
            HomeCard(
              title: 'Downloads',
              actions: [
                HomeCardAction(
                  label: 'Clear list',
                  icon: Icons.delete_outline,
                  onSelected: () => ran++,
                ),
              ],
              child: const SizedBox(height: 20),
            ),
          ),
        );
        await tester.tap(find.byIcon(Icons.more_horiz_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Hide this card'), findsNothing);
        await tester.tap(find.text('Clear list'));
        await tester.pumpAndSettle();
        expect(ran, 1);
      },
    );

    testWidgets('a card with no actions and no onHide has no menu button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const HomeCard(title: 'Plain', child: SizedBox(height: 20))),
      );
      expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    });

    testWidgets('tapping a card with onTap calls it', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          HomeCard(
            title: 'Tap me',
            onTap: () => taps++,
            child: const Text('body'),
          ),
        ),
      );
      await tester.tap(find.text('body'));
      expect(taps, 1);
    });

    testWidgets('a very long title is ellipsized without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          HomeCard(
            title: 'T' * 200,
            onHide: () {},
            child: const SizedBox(height: 10),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('PrivacyCard', () {
    testWidgets('shows the count and updates when the notifier changes', (
      tester,
    ) async {
      final blocked = ValueNotifier<int>(0);
      await tester.pumpWidget(
        _host(PrivacyCard(blocked: blocked, protectionOn: true, onOpen: () {})),
      );
      expect(find.text('0'), findsOneWidget);
      expect(
        find.text('trackers and ads blocked this session'),
        findsOneWidget,
      );
      blocked.value = 12;
      await tester.pump();
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('says Protection is off when it is off', (tester) async {
      await tester.pumpWidget(
        _host(
          PrivacyCard(
            blocked: ValueNotifier(7),
            protectionOn: false,
            onOpen: () {},
          ),
        ),
      );
      expect(find.text('Protection is off'), findsOneWidget);
      expect(find.text('7'), findsNothing);
    });

    testWidgets('has a semantics label with the count', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          PrivacyCard(
            blocked: ValueNotifier(12),
            protectionOn: true,
            onOpen: () {},
          ),
        ),
      );
      expect(
        find.bySemanticsLabel('12 trackers and ads blocked this session'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('tapping the card calls onOpen', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        _host(
          PrivacyCard(
            blocked: ValueNotifier(3),
            protectionOn: true,
            onOpen: () => opened++,
          ),
        ),
      );
      await tester.tap(find.text('3'));
      expect(opened, 1);
    });

    testWidgets('large counts are grouped in thousands', (tester) async {
      await tester.pumpWidget(
        _host(
          PrivacyCard(
            blocked: ValueNotifier(12345),
            protectionOn: true,
            onOpen: () {},
          ),
        ),
      );
      expect(find.text('12,345'), findsOneWidget);
    });
  });

  group('DownloadsCard', () {
    DownloadItem dl(
      String name, {
      DownloadStatus status = DownloadStatus.completed,
      int total = 100,
      int got = 100,
      int minute = 0,
    }) => DownloadItem(
      id: name,
      url: 'https://example.com/$name',
      filename: name,
      status: status,
      totalBytes: total,
      downloadedBytes: got,
      startedAt: DateTime(2026, 12, 8, 10, minute),
    );

    testWidgets('shows only the 3 newest downloads', (tester) async {
      final items = [for (var i = 0; i < 5; i++) dl('file$i.zip', minute: i)];
      await tester.pumpWidget(
        _host(DownloadsCard(items: items, onReveal: (_) {}, onOpenAll: () {})),
      );
      expect(find.text('file4.zip'), findsOneWidget);
      expect(find.text('file3.zip'), findsOneWidget);
      expect(find.text('file2.zip'), findsOneWidget);
      expect(find.text('file1.zip'), findsNothing);
      expect(find.text('file0.zip'), findsNothing);
    });

    testWidgets('shows progress for an active download', (tester) async {
      await tester.pumpWidget(
        _host(
          DownloadsCard(
            items: [
              dl(
                'big.iso',
                status: DownloadStatus.downloading,
                total: 100,
                got: 50,
              ),
            ],
            onReveal: (_) {},
            onOpenAll: () {},
          ),
        ),
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.5);
      expect(find.text('50%'), findsOneWidget);
    });

    testWidgets('a download with unknown size renders without error', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          DownloadsCard(
            items: [
              dl(
                'stream.bin',
                status: DownloadStatus.downloading,
                total: 0,
                got: 0,
              ),
            ],
            onReveal: (_) {},
            onOpenAll: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
    });

    testWidgets('tapping a download calls onReveal with it', (tester) async {
      DownloadItem? revealed;
      final item = dl('report.pdf');
      await tester.pumpWidget(
        _host(
          DownloadsCard(
            items: [item],
            onReveal: (d) => revealed = d,
            onOpenAll: () {},
          ),
        ),
      );
      await tester.tap(find.text('report.pdf'));
      expect(revealed, same(item));
    });

    testWidgets('the footer opens all downloads', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        _host(
          DownloadsCard(
            items: [dl('a.txt')],
            onReveal: (_) {},
            onOpenAll: () => opened++,
          ),
        ),
      );
      await tester.tap(find.text('All downloads'));
      expect(opened, 1);
    });

    testWidgets('a very long file name at text scale 1.5 does not overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Center(
                  child: SizedBox(
                    width: 320,
                    child: DownloadsCard(
                      items: [
                        dl(
                          '${'very-long-file-name-' * 12}.zip',
                          status: DownloadStatus.failed,
                        ),
                      ],
                      onReveal: (_) {},
                      onOpenAll: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('BookmarksCard', () {
    List<Map<String, dynamic>> marks(int n) => [
      for (var i = 0; i < n; i++)
        {'url': 'https://example.com/$i', 'title': 'B$i'},
    ];

    testWidgets('shows at most 6 and opens a url', (tester) async {
      String? opened;
      await tester.pumpWidget(
        _host(
          BookmarksCard(
            items: marks(8),
            onOpen: (u) => opened = u,
            onOpenAll: () {},
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        expect(find.text('B$i'), findsOneWidget, reason: 'B$i');
      }
      expect(find.text('B6'), findsNothing);
      expect(find.text('B7'), findsNothing);
      await tester.tap(find.text('B2'));
      expect(opened, 'https://example.com/2');
    });

    testWidgets('falls back to the address when the title is missing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          BookmarksCard(
            items: const [
              {'url': 'https://example.com/x'},
            ],
            onOpen: (_) {},
            onOpenAll: () {},
          ),
        ),
      );
      expect(find.text('https://example.com/x'), findsOneWidget);
    });

    testWidgets('the footer opens all bookmarks', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        _host(
          BookmarksCard(
            items: marks(1),
            onOpen: (_) {},
            onOpenAll: () => opened++,
          ),
        ),
      );
      await tester.tap(find.text('All bookmarks'));
      expect(opened, 1);
    });

    testWidgets('very long titles at text scale 1.5 do not overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Center(
                  child: SizedBox(
                    width: 320,
                    child: BookmarksCard(
                      items: [
                        {
                          'url': 'https://${'sub.' * 20}example.com/',
                          'title': 'W' * 300,
                        },
                      ],
                      onOpen: (_) {},
                      onOpenAll: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('RecentlyClosedCard', () {
    List<TabSnapshot> tabs(int n) => [
      for (var i = 0; i < n; i++)
        TabSnapshot(url: 'https://site$i.example/page', title: 'T$i'),
    ];

    testWidgets('shows at most 4 and reopens the tapped one', (tester) async {
      final list = tabs(6);
      TabSnapshot? reopened;
      await tester.pumpWidget(
        _host(RecentlyClosedCard(tabs: list, onReopen: (t) => reopened = t)),
      );
      for (var i = 0; i < 4; i++) {
        expect(find.text('T$i'), findsOneWidget, reason: 'T$i');
      }
      expect(find.text('T4'), findsNothing);
      await tester.tap(find.text('T1'));
      expect(reopened, same(list[1]));
    });

    testWidgets('an empty title shows the host instead', (tester) async {
      await tester.pumpWidget(
        _host(
          RecentlyClosedCard(
            tabs: [TabSnapshot(url: 'https://untitled.example/x', title: '')],
            onReopen: (_) {},
          ),
        ),
      );
      expect(find.text('untitled.example'), findsWidgets);
    });

    testWidgets('very long titles at text scale 1.5 do not overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Center(
                  child: SizedBox(
                    width: 320,
                    child: RecentlyClosedCard(
                      tabs: [
                        TabSnapshot(
                          url: 'https://${'a' * 80}.example/',
                          title: 'L' * 300,
                        ),
                      ],
                      onReopen: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
