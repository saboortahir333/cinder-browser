import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/browser/session_model.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/ui/chrome/cinder_menu.dart';
import 'package:saboor_browser/ui/start/cards/bookmarks_card.dart';
import 'package:saboor_browser/ui/start/cards/downloads_card.dart';
import 'package:saboor_browser/ui/start/cards/home_card_prefs.dart';
import 'package:saboor_browser/ui/start/cards/home_cards_section.dart';
import 'package:saboor_browser/ui/start/cards/privacy_card.dart';
import 'package:saboor_browser/ui/start/cards/recently_closed_card.dart';

class _MemStore implements HomeCardStore {
  final map = <String, bool>{};
  @override
  Future<bool?> getBool(String key) async => map[key];
  @override
  Future<void> setBool(String key, bool value) async => map[key] = value;
}

Future<void> _show(
  WidgetTester tester, {
  HomeCardPrefs? prefs,
  List<DownloadItem> downloads = const [],
  List<Map<String, dynamic>> bookmarks = const [],
  List<TabSnapshot> closed = const [],
  double width = 760,
}) async {
  tester.view.physicalSize = Size(width + 40, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: SizedBox(
              width: width,
              child: HomeCardsSection(
                prefs: prefs ?? HomeCardPrefs(store: _MemStore()),
                blocked: ValueNotifier<int>(5),
                protectionOn: true,
                downloads: () => downloads,
                downloadsRevision: ValueNotifier<int>(0),
                loadBookmarks: () async => bookmarks,
                closedTabs: closed,
                onOpenPrivacy: () {},
                onRevealDownload: (_) {},
                onOpenDownloads: () {},
                onOpenUrl: (_) {},
                onOpenBookmarks: () {},
                onReopenTab: (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

DownloadItem _download(String name) => DownloadItem(
  id: name,
  url: 'https://example.com/$name',
  filename: name,
  status: DownloadStatus.completed,
);

void main() {
  group('HomeCardsSection', () {
    testWidgets(
      'hides empty downloads, bookmarks and closed-tabs cards but keeps privacy',
      (tester) async {
        await _show(tester);
        expect(find.byType(PrivacyCard), findsOneWidget);
        expect(find.byType(DownloadsCard), findsNothing);
        expect(find.byType(BookmarksCard), findsNothing);
        expect(find.byType(RecentlyClosedCard), findsNothing);
      },
    );

    testWidgets('shows a card as soon as it has something to show', (
      tester,
    ) async {
      await _show(
        tester,
        downloads: [_download('a.zip')],
        bookmarks: [
          {'url': 'https://example.com', 'title': 'Example'},
        ],
        closed: [TabSnapshot(url: 'https://closed.example', title: 'Closed')],
      );
      expect(find.byType(DownloadsCard), findsOneWidget);
      expect(find.byType(BookmarksCard), findsOneWidget);
      expect(find.byType(RecentlyClosedCard), findsOneWidget);
    });

    testWidgets('a card turned off in prefs is not shown', (tester) async {
      final prefs = HomeCardPrefs(store: _MemStore());
      await prefs.setOn(HomeCardId.privacy, false);
      await prefs.setOn(HomeCardId.downloads, false);
      await _show(tester, prefs: prefs, downloads: [_download('a.zip')]);
      expect(find.byType(PrivacyCard), findsNothing);
      expect(find.byType(DownloadsCard), findsNothing);
    });

    testWidgets(
      'turning a card on again brings it back without a rebuild from outside',
      (tester) async {
        final prefs = HomeCardPrefs(store: _MemStore());
        await prefs.setOn(HomeCardId.privacy, false);
        await _show(tester, prefs: prefs);
        expect(find.byType(PrivacyCard), findsNothing);
        await prefs.setOn(HomeCardId.privacy, true);
        await tester.pump();
        expect(find.byType(PrivacyCard), findsOneWidget);
      },
    );

    testWidgets('hiding a card from its own menu turns it off in prefs', (
      tester,
    ) async {
      final store = _MemStore();
      await _show(tester, prefs: HomeCardPrefs(store: store));
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide this card'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyCard), findsNothing);
      expect(store.map['home.card.privacy'], isFalse);
    });

    testWidgets('two cards per row at 760 px and one per row at 400 px', (
      tester,
    ) async {
      Future<void> twoCards(double width) =>
          _show(tester, width: width, downloads: [_download('a.zip')]);

      await twoCards(760);
      var a = tester.getTopLeft(find.byType(PrivacyCard));
      var b = tester.getTopLeft(find.byType(DownloadsCard));
      expect(a.dy, b.dy, reason: 'same row when wide');
      expect(b.dx, greaterThan(a.dx));

      await twoCards(400);
      a = tester.getTopLeft(find.byType(PrivacyCard));
      b = tester.getTopLeft(find.byType(DownloadsCard));
      expect(a.dx, b.dx, reason: 'stacked when narrow');
      expect(b.dy, greaterThan(a.dy));
    });

    testWidgets('loads bookmarks once, not on every rebuild', (tester) async {
      var loads = 0;
      final prefs = HomeCardPrefs(store: _MemStore());
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Widget build() => MaterialApp(
        home: Scaffold(
          body: HomeCardsSection(
            prefs: prefs,
            blocked: ValueNotifier<int>(0),
            protectionOn: true,
            downloads: () => const [],
            downloadsRevision: ValueNotifier<int>(0),
            loadBookmarks: () async {
              loads++;
              return const [];
            },
            closedTabs: const [],
            onOpenPrivacy: () {},
            onRevealDownload: (_) {},
            onOpenDownloads: () {},
            onOpenUrl: (_) {},
            onOpenBookmarks: () {},
            onReopenTab: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(build());
      await tester.pumpWidget(build());
      await tester.pumpWidget(build());
      expect(loads, 1);
    });
  });

  group('homeCustomizeEntries', () {
    test('marks the on cards as checked and ends with themes', () async {
      final prefs = HomeCardPrefs(store: _MemStore());
      await prefs.setOn(HomeCardId.downloads, false);
      final entries = homeCustomizeEntries(prefs: prefs, weatherOn: true);

      final items = entries.whereType<CinderMenuItem<String>>().toList();
      CinderMenuItem<String> item(String v) =>
          items.firstWhere((i) => i.value == v);
      expect(item('topSites').checked, isTrue);
      expect(item('weather').checked, isTrue);
      expect(item('privacy').checked, isTrue);
      expect(item('downloads').checked, isFalse);
      expect(item('bookmarks').checked, isTrue);
      expect(item('recentlyClosed').checked, isTrue);
      expect(item('recentPages').checked, isTrue);

      expect(entries[entries.length - 2], isA<CinderMenuDivider<String>>());
      final last = entries.last as CinderMenuItem<String>;
      expect(last.value, 'themes');
      expect(last.label, contains('Themes'));
    });

    test('weather reflects its own switch', () {
      final prefs = HomeCardPrefs(store: _MemStore());
      final entries = homeCustomizeEntries(prefs: prefs, weatherOn: false);
      final weather = entries.whereType<CinderMenuItem<String>>().firstWhere(
        (i) => i.value == 'weather',
      );
      expect(weather.checked, isFalse);
    });
  });
}
