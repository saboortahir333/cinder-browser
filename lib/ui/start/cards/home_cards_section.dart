import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:saboor_browser/browser/session_model.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/ui/chrome/cinder_menu.dart';
import 'package:saboor_browser/ui/start/cards/bookmarks_card.dart';
import 'package:saboor_browser/ui/start/cards/downloads_card.dart';
import 'package:saboor_browser/ui/start/cards/home_card_prefs.dart';
import 'package:saboor_browser/ui/start/cards/privacy_card.dart';
import 'package:saboor_browser/ui/start/cards/recently_closed_card.dart';

/// The home page's row of cards: Privacy, Downloads, Bookmarks and Recently
/// closed. Privacy shows whenever it is on; the others only when they have
/// something to show. Two cards per row when there is room, one otherwise.
class HomeCardsSection extends StatefulWidget {
  const HomeCardsSection({
    super.key,
    required this.prefs,
    required this.blocked,
    required this.protectionOn,
    required this.downloads,
    required this.downloadsRevision,
    required this.loadBookmarks,
    required this.closedTabs,
    required this.onOpenPrivacy,
    required this.onRevealDownload,
    required this.onOpenDownloads,
    required this.onOpenUrl,
    required this.onOpenBookmarks,
    required this.onReopenTab,
    this.bottomGap = 0,
  });

  final HomeCardPrefs prefs;
  final ValueListenable<int> blocked;
  final bool protectionOn;
  final List<DownloadItem> Function() downloads;

  /// Changes whenever [downloads] does; only the cards rebuild, not the page.
  final ValueListenable<int> downloadsRevision;
  final Future<List<Map<String, dynamic>>> Function() loadBookmarks;

  /// Most recent first.
  final List<TabSnapshot> closedTabs;
  final VoidCallback onOpenPrivacy;
  final void Function(DownloadItem item) onRevealDownload;
  final VoidCallback onOpenDownloads;
  final void Function(String url) onOpenUrl;
  final VoidCallback onOpenBookmarks;
  final void Function(TabSnapshot tab) onReopenTab;

  /// Space left under the cards when there are any (nothing when there are none).
  final double bottomGap;

  /// Window width from which the cards go two to a row.
  static const double twoUpFrom = 640;
  static const double gap = 14;

  @override
  State<HomeCardsSection> createState() => _HomeCardsSectionState();
}

class _HomeCardsSectionState extends State<HomeCardsSection> {
  late final Future<List<Map<String, dynamic>>> _bookmarks = _loadBookmarks();

  Future<List<Map<String, dynamic>>> _loadBookmarks() async {
    try {
      return await widget.loadBookmarks();
    } catch (_) {
      // A card that cannot load is simply not shown.
      return const [];
    }
  }

  VoidCallback _hide(HomeCardId id) =>
      () => widget.prefs.setOn(id, false);

  @override
  Widget build(BuildContext context) {
    final prefs = widget.prefs;
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, widget.downloadsRevision]),
      builder: (context, _) => FutureBuilder<List<Map<String, dynamic>>>(
        future: _bookmarks,
        builder: (context, snapshot) {
          final cards = <Widget>[];
          if (prefs.isOn(HomeCardId.privacy)) {
            cards.add(
              PrivacyCard(
                key: const ValueKey('home-card-privacy'),
                blocked: widget.blocked,
                protectionOn: widget.protectionOn,
                onOpen: widget.onOpenPrivacy,
                onHide: _hide(HomeCardId.privacy),
              ),
            );
          }
          final downloads = widget.downloads();
          if (prefs.isOn(HomeCardId.downloads) && downloads.isNotEmpty) {
            cards.add(
              DownloadsCard(
                key: const ValueKey('home-card-downloads'),
                items: downloads,
                onReveal: widget.onRevealDownload,
                onOpenAll: widget.onOpenDownloads,
                onHide: _hide(HomeCardId.downloads),
              ),
            );
          }
          final marks = snapshot.data ?? const <Map<String, dynamic>>[];
          if (prefs.isOn(HomeCardId.bookmarks) && marks.isNotEmpty) {
            cards.add(
              BookmarksCard(
                key: const ValueKey('home-card-bookmarks'),
                items: marks,
                onOpen: widget.onOpenUrl,
                onOpenAll: widget.onOpenBookmarks,
                onHide: _hide(HomeCardId.bookmarks),
              ),
            );
          }
          if (prefs.isOn(HomeCardId.recentlyClosed) &&
              widget.closedTabs.isNotEmpty) {
            cards.add(
              RecentlyClosedCard(
                key: const ValueKey('home-card-closed'),
                tabs: widget.closedTabs,
                onReopen: widget.onReopenTab,
                onHide: _hide(HomeCardId.recentlyClosed),
              ),
            );
          }
          if (cards.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(bottom: widget.bottomGap),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final twoUp =
                    constraints.maxWidth >= HomeCardsSection.twoUpFrom;
                final width = twoUp
                    ? (constraints.maxWidth - HomeCardsSection.gap) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: HomeCardsSection.gap,
                  runSpacing: HomeCardsSection.gap,
                  children: [
                    for (final card in cards)
                      SizedBox(width: width, child: card),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// The Customize menu: one check item per block of the home page, then a way
/// into Themes & wallpapers. Values are the [HomeCardId] names plus `weather`
/// (its own switch in WeatherService) and `themes`.
List<CinderMenuEntry<String>> homeCustomizeEntries({
  required HomeCardPrefs prefs,
  required bool weatherOn,
}) {
  CinderMenuItem<String> card(HomeCardId id, String label, IconData icon) =>
      CinderMenuItem<String>(
        value: id.name,
        label: label,
        icon: icon,
        checked: prefs.isOn(id),
      );
  return [
    card(HomeCardId.topSites, 'Top sites', Icons.grid_view_rounded),
    CinderMenuItem<String>(
      value: 'weather',
      label: 'Weather',
      icon: Icons.wb_sunny_outlined,
      checked: weatherOn,
    ),
    card(HomeCardId.privacy, 'Privacy', Icons.shield_outlined),
    card(HomeCardId.downloads, 'Downloads', Icons.download_rounded),
    card(HomeCardId.bookmarks, 'Bookmarks', Icons.bookmarks_outlined),
    card(HomeCardId.recentlyClosed, 'Recently closed', Icons.restore_rounded),
    card(HomeCardId.recentPages, 'Recent pages', Icons.history_rounded),
    const CinderMenuDivider<String>(),
    const CinderMenuItem<String>(
      value: 'themes',
      label: 'Themes & wallpapers…',
      icon: Icons.palette_outlined,
    ),
  ];
}
