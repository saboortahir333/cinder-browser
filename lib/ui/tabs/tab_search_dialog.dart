import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/utils/tab_search.dart';

/// Opens "Search tabs" (Ctrl+Shift+A): a small panel over the page that finds an
/// open tab by title or address and jumps to it.
///
/// [entries] is asked again after a tab is closed from the list (right away,
/// and once more if [onCloseTab] returned a future that has now finished), so
/// it must return the tabs as they are now. [onSelect] runs after the panel has
/// closed. Nothing typed here is stored or sent anywhere.
Future<void> showTabSearch(
  BuildContext context, {
  required BrowserPalette palette,
  required List<TabSearchEntry> Function() entries,
  required void Function(String id) onSelect,
  required FutureOr<void> Function(String id) onCloseTab,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close tab search',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (context, animation, _, child) {
      if (MediaQuery.of(context).disableAnimations) return child;
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: child,
      );
    },
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Align(
        alignment: const Alignment(0, -0.5),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
            child: TabSearchPanel(
              palette: palette,
              entries: entries,
              onCloseTab: onCloseTab,
              onSelect: (id) {
                Navigator.of(dialogContext).pop();
                onSelect(id);
              },
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The search box and the list under it.
class TabSearchPanel extends StatefulWidget {
  const TabSearchPanel({
    super.key,
    required this.palette,
    required this.entries,
    required this.onSelect,
    required this.onCloseTab,
    required this.onClose,
  });

  final BrowserPalette palette;
  final List<TabSearchEntry> Function() entries;
  final void Function(String id) onSelect;
  final FutureOr<void> Function(String id) onCloseTab;
  final VoidCallback onClose;

  /// Height of one row at normal text size. Rows have a fixed height so the
  /// highlighted one can be scrolled into view without measuring; the height
  /// grows with the text size setting so larger text is not cut off.
  static const double rowExtent = 60;

  @override
  State<TabSearchPanel> createState() => _TabSearchPanelState();
}

class _TabSearchPanelState extends State<TabSearchPanel> {
  final _field = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  List<TabSearchEntry> _all = const [];
  List<TabSearchEntry> _results = const [];
  int _index = 0;
  bool _done = false;
  double _extent = TabSearchPanel.rowExtent;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _field.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Re-reads the tabs and re-runs the search. The highlight goes back to the
  /// first result unless [keepIndex] says the list only lost a row.
  void _refresh({bool keepIndex = false}) {
    _all = widget.entries();
    _results = searchTabs(_all, _field.text);
    if (!keepIndex) _index = 0;
    if (_index >= _results.length) _index = _results.isEmpty ? 0 : _results.length - 1;
  }

  void _onQuery(String _) {
    setState(_refresh);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Moves the highlight by [delta], wrapping at both ends.
  void _move(int delta) {
    if (_results.isEmpty) return;
    setState(() => _index = (_index + delta) % _results.length);
    _reveal();
  }

  /// Jumps the highlight to [to], stopping at the ends.
  void _jump(int to) {
    if (_results.isEmpty) return;
    setState(() => _index = to.clamp(0, _results.length - 1));
    _reveal();
  }

  /// Scrolls just enough to show the highlighted row.
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final pos = _scroll.position;
      final top = _index * _extent;
      final bottom = top + _extent;
      if (top < pos.pixels) {
        _scroll.jumpTo(top);
      } else if (bottom > pos.pixels + pos.viewportDimension) {
        _scroll.jumpTo(bottom - pos.viewportDimension);
      }
    });
  }

  void _select(TabSearchEntry e) {
    if (_done) return;
    _done = true;
    widget.onSelect(e.id);
  }

  void _dismiss() {
    if (_done) return;
    _done = true;
    widget.onClose();
  }

  void _submit() {
    if (_results.isEmpty) return;
    _select(_results[_index]);
  }

  Future<void> _closeTab(TabSearchEntry e) async {
    final pending = widget.onCloseTab(e.id);
    setState(() => _refresh(keepIndex: true));
    if (pending is Future) {
      try {
        await pending;
      } catch (_) {
        // The browser reports its own problems; the list just re-reads below.
      }
      if (mounted) setState(() => _refresh(keepIndex: true));
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) _dismiss();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _jump(_index + 6);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _jump(_index - 6);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final dark = p.isDark;
    final query = _field.text.trim();
    // Two text lines plus padding; follows the user's text size (up to 2x).
    final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
    _extent = (TabSearchPanel.rowExtent * textScale).ceilToDouble();
    final noun = _all.length == 1 ? 'tab' : 'tabs';
    final countText = query.isEmpty
        ? '${_all.length} open $noun'
        : '${_results.length} of ${_all.length} $noun';

    return Material(
      color: p.chrome,
      elevation: 14,
      shadowColor: Colors.black.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: (dark ? Colors.white : Colors.black).withValues(alpha: dark ? 0.16 : 0.10),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, color: p.muted, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Focus(
                      onKeyEvent: _onKey,
                      child: TextField(
                        controller: _field,
                        focusNode: _focus,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onChanged: _onQuery,
                        onSubmitted: (_) {
                          _submit();
                          // Keep typing possible when the search had no result.
                          if (!_done) _focus.requestFocus();
                        },
                        style: TextStyle(color: p.ink, fontSize: 17),
                        cursorColor: p.accent,
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search tabs',
                          hintStyle: TextStyle(color: p.muted, fontSize: 17),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close (Esc)',
                    onPressed: _dismiss,
                    icon: Icon(Icons.close_rounded, color: p.muted, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.muted.withValues(alpha: 0.25)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(countText, style: TextStyle(color: p.muted, fontSize: 12)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        '↑↓ move · Enter open · Esc close',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _results.isEmpty
                  ? _Empty(palette: p, query: query, anyTabs: _all.isNotEmpty)
                  : ListView.builder(
                      controller: _scroll,
                      itemExtent: _extent,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                      itemCount: _results.length,
                      itemBuilder: (context, i) {
                        final e = _results[i];
                        return _Row(
                          key: ValueKey(e.id),
                          entry: e,
                          palette: p,
                          highlighted: i == _index,
                          onHover: () {
                            if (_index != i) setState(() => _index = i);
                          },
                          onOpen: () => _select(e),
                          onClose: () => _closeTab(e),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.entry,
    required this.palette,
    required this.highlighted,
    required this.onHover,
    required this.onOpen,
    required this.onClose,
  });

  final TabSearchEntry entry;
  final BrowserPalette palette;
  final bool highlighted;
  final VoidCallback onHover;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final e = entry;
    final group = e.groupName?.trim() ?? '';
    final badges = <String>[
      if (e.current) 'Current',
      if (e.pinned) 'Pinned',
      if (e.sleeping) 'Asleep',
      if (group.isNotEmpty) group,
    ];
    final spoken = [
      e.displayTitle,
      if (e.displayUrl.isNotEmpty) e.displayUrl,
      ...badges,
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MouseRegion(
        onHover: (_) => onHover(),
        child: Semantics(
          container: true,
          selected: highlighted,
          label: spoken,
          child: Material(
            color: highlighted
                ? p.accent.withValues(alpha: p.isDark ? 0.24 : 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
                child: Row(
                  children: [
                    SiteGlyph(host: e.host, size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                flex: 4,
                                child: Text(
                                  e.displayTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              for (final b in badges) ...[
                                const SizedBox(width: 6),
                                Flexible(child: _Badge(b, p, strong: b == 'Current' && e.current)),
                              ],
                            ],
                          ),
                          if (e.displayUrl.isNotEmpty)
                            Text(
                              e.displayUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.muted, fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close tab',
                      onPressed: onClose,
                      icon: Icon(Icons.close_rounded, color: p.muted, size: 18),
                      splashRadius: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.palette, {this.strong = false});

  final String text;
  final BrowserPalette palette;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: strong ? p.accent.withValues(alpha: 0.2) : p.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: strong ? p.accent : p.muted,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.palette, required this.query, required this.anyTabs});

  final BrowserPalette palette;
  final String query;
  final bool anyTabs;

  @override
  Widget build(BuildContext context) {
    final shown = query.length > 60 ? '${query.substring(0, 60)}…' : query;
    final text = anyTabs ? 'No tab matches “$shown”.' : 'No open tabs.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      child: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, color: palette.muted, size: 34),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.muted, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
