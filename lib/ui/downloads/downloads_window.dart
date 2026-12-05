import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/utils/download_format.dart';

/// Opens the Downloads window: a frosted-glass panel over the page with live
/// progress, search, filters and per-file actions.
///
/// [onOpen], [onReveal], [onPause], [onResume] and [onCancel] return a short
/// problem to show ("That file is no longer there."), or null on success.
Future<void> showDownloadsWindow(
  BuildContext context, {
  required BrowserPalette palette,
  required ValueListenable<int> revision,
  required List<DownloadItem> Function() items,
  required Future<void> Function(DownloadItem item) onRemove,
  required Future<void> Function() onClearFinished,
  required VoidCallback onNewDownload,
  required Future<String?> Function(DownloadItem item) onOpen,
  required Future<String?> Function(DownloadItem item) onReveal,
  required Future<String?> Function(DownloadItem item) onPause,
  required Future<String?> Function(DownloadItem item) onResume,
  required Future<String?> Function(DownloadItem item) onCancel,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close downloads',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (context, animation, _, child) {
      if (MediaQuery.of(context).disableAnimations) return child;
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.965, end: 1).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900, maxHeight: 700),
            child: DownloadsPanel(
              palette: palette,
              revision: revision,
              items: items,
              onRemove: onRemove,
              onClearFinished: onClearFinished,
              onNewDownload: () {
                Navigator.of(dialogContext).pop();
                onNewDownload();
              },
              onOpen: onOpen,
              onReveal: onReveal,
              onPause: onPause,
              onResume: onResume,
              onCancel: onCancel,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Icon and colour for a kind of file.
({IconData icon, Color color}) categoryLook(DownloadCategory c) => switch (c) {
  DownloadCategory.image => (icon: Icons.image_rounded, color: const Color(0xFF38BDF8)),
  DownloadCategory.video => (icon: Icons.movie_rounded, color: const Color(0xFFF472B6)),
  DownloadCategory.audio => (icon: Icons.music_note_rounded, color: const Color(0xFFA78BFA)),
  DownloadCategory.archive => (icon: Icons.folder_zip_rounded, color: const Color(0xFFFBBF24)),
  DownloadCategory.document => (icon: Icons.description_rounded, color: const Color(0xFF818CF8)),
  DownloadCategory.app => (icon: Icons.widgets_rounded, color: const Color(0xFF2DD4BF)),
  DownloadCategory.other => (icon: Icons.insert_drive_file_rounded, color: const Color(0xFF94A3B8)),
};

class DownloadsPanel extends StatefulWidget {
  const DownloadsPanel({
    super.key,
    required this.palette,
    required this.revision,
    required this.items,
    required this.onRemove,
    required this.onClearFinished,
    required this.onNewDownload,
    required this.onOpen,
    required this.onReveal,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onClose,
    this.clock,
  });

  final BrowserPalette palette;

  /// Bumped whenever a download changes.
  final ValueListenable<int> revision;
  final List<DownloadItem> Function() items;
  final Future<void> Function(DownloadItem item) onRemove;
  final Future<void> Function() onClearFinished;
  final VoidCallback onNewDownload;
  final Future<String?> Function(DownloadItem item) onOpen;
  final Future<String?> Function(DownloadItem item) onReveal;

  /// Pause, resume and cancel a transfer; each returns a problem to show, or
  /// null when it worked.
  final Future<String?> Function(DownloadItem item) onPause;
  final Future<String?> Function(DownloadItem item) onResume;
  final Future<String?> Function(DownloadItem item) onCancel;
  final VoidCallback onClose;

  /// For tests.
  final DateTime Function()? clock;

  @override
  State<DownloadsPanel> createState() => _DownloadsPanelState();
}

class _DownloadsPanelState extends State<DownloadsPanel> {
  final _search = TextEditingController();
  DownloadFilter _filter = DownloadFilter.all;
  String? _notice;
  Timer? _noticeTimer;

  BrowserPalette get _p => widget.palette;
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _say(String? message) {
    if (message == null || !mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _GlassPanel(
      palette: _p,
      child: ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, _) {
          final all = widget.items();
          final counts = countByFilter(all);
          final shown = filterDownloads(all, filter: _filter, query: _search.text);
          final running = all.where((i) => i.status == DownloadStatus.downloading);
          final pausedCount = all
              .where((i) => i.status == DownloadStatus.paused)
              .length;
          final speed = running.fold<double>(0, (s, i) => s + i.speedBytesPerSec);
          // "Clear finished" keeps anything still going or paused.
          final finished = all.where(
            (i) =>
                i.status != DownloadStatus.downloading &&
                i.status != DownloadStatus.paused,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(
                palette: _p,
                subtitle: running.isNotEmpty || pausedCount > 0
                    ? [
                        if (running.isNotEmpty)
                          '${running.length} downloading'
                              '${speed >= 1 ? ' · ${formatSpeed(speed)}' : ''}',
                        if (pausedCount > 0) '$pausedCount paused',
                      ].join(' · ')
                    : all.isEmpty
                    ? 'Nothing downloaded yet'
                    : '${all.length} ${all.length == 1 ? 'file' : 'files'}',
                busy: running.isNotEmpty,
                canClear: finished.isNotEmpty,
                onNew: widget.onNewDownload,
                onClear: () => unawaited(widget.onClearFinished()),
                onClose: widget.onClose,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: _SearchField(
                        palette: _p,
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    for (final f in DownloadFilter.values) ...[
                      _FilterChip(
                        palette: _p,
                        label: _filterLabel(f),
                        count: counts[f] ?? 0,
                        selected: _filter == f,
                        onTap: () => setState(() => _filter = f),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? _Empty(
                        palette: _p,
                        nothingAtAll: all.isEmpty,
                        onNew: widget.onNewDownload,
                        onClearSearch: () => setState(() {
                          _search.clear();
                          _filter = DownloadFilter.all;
                        }),
                      )
                    : _List(
                        palette: _p,
                        groups: groupByDay(shown, _now),
                        onOpen: (i) async => _say(await widget.onOpen(i)),
                        onReveal: (i) async => _say(await widget.onReveal(i)),
                        onPause: (i) async => _say(await widget.onPause(i)),
                        onResume: (i) async => _say(await widget.onResume(i)),
                        onCancel: (i) async => _say(await widget.onCancel(i)),
                        onRemove: (i) => unawaited(widget.onRemove(i)),
                      ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 160),
                child: _notice == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                        child: _Toast(palette: _p, text: _notice!),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _filterLabel(DownloadFilter f) => switch (f) {
    DownloadFilter.all => 'All',
    DownloadFilter.active => 'Active',
    DownloadFilter.completed => 'Completed',
    DownloadFilter.failed => 'Failed',
  };
}

/// The frosted surface: a live blur of whatever is behind the window (one
/// surface, so the cost does not multiply like per-tile blurs would), a tinted
/// gradient, a faint accent glow and a hairline edge.
class _GlassPanel extends StatelessWidget {
  const _GlassPanel({required this.palette, required this.child});

  final BrowserPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = palette.isDark;
    // High-contrast themes stay solid: transparency would hurt legibility.
    final solid = palette.id.startsWith('high-contrast');
    final radius = BorderRadius.circular(28);
    final edge = (dark ? Colors.white : Colors.black).withValues(
      alpha: solid ? 1 : (dark ? 0.16 : 0.10),
    );
    Widget surface = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: edge),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.chrome.withValues(alpha: solid ? 1 : (dark ? 0.70 : 0.78)),
            palette.chrome.withValues(alpha: solid ? 1 : (dark ? 0.52 : 0.60)),
          ],
        ),
      ),
      child: Stack(
        children: [
          if (!solid)
            Positioned(
              top: -110,
              right: -80,
              child: IgnorePointer(
                child: Container(
                  width: 360,
                  height: 360,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        palette.accent.withValues(alpha: dark ? 0.22 : 0.16),
                        palette.accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
    if (!solid) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: surface,
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.5 : 0.22),
              blurRadius: 60,
              offset: const Offset(0, 24),
            ),
          ],
        ),
        child: ClipRRect(borderRadius: radius, child: surface),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.palette,
    required this.subtitle,
    required this.busy,
    required this.canClear,
    required this.onNew,
    required this.onClear,
    required this.onClose,
  });

  final BrowserPalette palette;
  final String subtitle;
  final bool busy;
  final bool canClear;
  final VoidCallback onNew;
  final VoidCallback onClear;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.accent.withValues(alpha: 0.95),
                  Color.lerp(p.accent, Colors.black, 0.28)!,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: p.accent.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(
              busy ? Icons.downloading_rounded : Icons.download_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Downloads',
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: p.muted, fontSize: 12.5)),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: canClear ? onClear : null,
            style: TextButton.styleFrom(
              foregroundColor: p.muted,
              disabledForegroundColor: p.muted.withValues(alpha: 0.4),
            ),
            icon: const Icon(Icons.cleaning_services_outlined, size: 17),
            label: const Text('Clear finished'),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: onNew,
            style: FilledButton.styleFrom(
              backgroundColor: p.accent.withValues(alpha: 0.18),
              foregroundColor: p.ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: p.accent.withValues(alpha: 0.4)),
              ),
            ),
            icon: const Icon(Icons.add_link_rounded, size: 18),
            label: const Text('New download'),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Close',
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: p.muted),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.palette,
    required this.controller,
    required this.onChanged,
  });

  final BrowserPalette palette;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SizedBox(
      height: 42,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(color: p.ink, fontSize: 14),
        cursorColor: p.accent,
        decoration: InputDecoration(
          hintText: 'Search downloads',
          hintStyle: TextStyle(color: p.muted),
          isDense: true,
          filled: true,
          fillColor: p.ink.withValues(alpha: 0.07),
          prefixIcon: Icon(Icons.search_rounded, color: p.muted, size: 20),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: Icon(Icons.close_rounded, color: p.muted, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: p.ink.withValues(alpha: 0.10)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: p.ink.withValues(alpha: 0.10)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: p.accent, width: 1.4),
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.palette,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final BrowserPalette palette;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected
                ? p.accent.withValues(alpha: 0.20)
                : p.ink.withValues(alpha: 0.05),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: 0.55)
                  : p.ink.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: selected ? p.ink : p.muted,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  color: selected ? p.accent : p.muted.withValues(alpha: 0.8),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.palette,
    required this.groups,
    required this.onOpen,
    required this.onReveal,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onRemove,
  });

  final BrowserPalette palette;
  final List<(DownloadDay, List<DownloadItem>)> groups;
  final Future<void> Function(DownloadItem) onOpen;
  final Future<void> Function(DownloadItem) onReveal;
  final Future<void> Function(DownloadItem) onPause;
  final Future<void> Function(DownloadItem) onResume;
  final Future<void> Function(DownloadItem) onCancel;
  final void Function(DownloadItem) onRemove;

  @override
  Widget build(BuildContext context) {
    final rows = <Object>[
      for (final g in groups) ...[g.$1, ...g.$2],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        if (row is DownloadDay) {
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 14, bottom: 8, left: 4),
            child: Text(
              dayTitle(row).toUpperCase(),
              style: TextStyle(
                color: palette.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
          );
        }
        final item = row as DownloadItem;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _DownloadTile(
            key: ValueKey(item.id),
            palette: palette,
            item: item,
            onOpen: () => unawaited(onOpen(item)),
            onReveal: () => unawaited(onReveal(item)),
            onPause: () => onPause(item),
            onResume: () => onResume(item),
            onCancel: () => onCancel(item),
            onRemove: () => onRemove(item),
          ),
        );
      },
    );
  }
}

class _DownloadTile extends StatefulWidget {
  const _DownloadTile({
    super.key,
    required this.palette,
    required this.item,
    required this.onOpen,
    required this.onReveal,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onRemove,
  });

  final BrowserPalette palette;
  final DownloadItem item;
  final VoidCallback onOpen;
  final VoidCallback onReveal;
  final Future<void> Function() onPause;
  final Future<void> Function() onResume;
  final Future<void> Function() onCancel;
  final VoidCallback onRemove;

  @override
  State<_DownloadTile> createState() => _DownloadTileState();
}

class _DownloadTileState extends State<_DownloadTile> {
  bool _hover = false;
  bool _copied = false;
  Timer? _copiedTimer;

  /// A pause / resume / cancel is in flight: ignore further taps until it
  /// answers, so a double click cannot send the request twice.
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: widget.item.url));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final item = widget.item;
    final look = categoryLook(categoryFor(item.filename));
    // The bright tones read well on dark glass; on light glass they need to be
    // deeper to stay legible.
    Color legible(Color c, [double amount = 0.38]) =>
        p.isDark ? c : Color.lerp(c, Colors.black, amount)!;
    final downloading = item.status == DownloadStatus.downloading;
    final paused = item.status == DownloadStatus.paused;
    final done = item.status == DownloadStatus.completed;
    final failed = item.status == DownloadStatus.failed;
    final cancelled = item.status == DownloadStatus.cancelled;
    final host = sourceHost(item.url);
    final meta = [
      if (host.isNotEmpty) host,
      if (item.totalBytes > 0) formatFileSize(item.totalBytes),
      formatClock(item.startedAt),
    ].join('  ·  ');

    return Semantics(
      container: true,
      label:
          '${item.filename}, ${downloading
              ? 'downloading ${(item.progress * 100).round()} percent'
              : paused
              ? 'paused at ${(item.progress * 100).round()} percent'
              : done
              ? 'completed'
              : failed
              ? 'failed'
              : 'cancelled'}',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: p.ink.withValues(alpha: _hover ? 0.10 : 0.055),
            border: Border.all(
              color: downloading
                  ? p.accent.withValues(alpha: 0.35)
                  : p.ink.withValues(alpha: _hover ? 0.16 : 0.08),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          look.color.withValues(alpha: 0.32),
                          look.color.withValues(alpha: 0.12),
                        ],
                      ),
                      border: Border.all(color: look.color.withValues(alpha: 0.30)),
                    ),
                    child: Icon(look.icon, color: legible(look.color, 0.3), size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (downloading || paused) ...[
                    if (downloading)
                      _Action(
                        palette: p,
                        icon: Icons.pause_rounded,
                        tooltip: 'Pause',
                        onTap: () => unawaited(_run(widget.onPause)),
                      )
                    else
                      _Action(
                        palette: p,
                        icon: Icons.play_arrow_rounded,
                        tooltip: 'Resume',
                        color: p.accent,
                        onTap: () => unawaited(_run(widget.onResume)),
                      ),
                    _Action(
                      palette: p,
                      icon: Icons.close_rounded,
                      tooltip: 'Cancel download',
                      onTap: () => unawaited(_run(widget.onCancel)),
                    ),
                  ] else ...[
                    if (done) ...[
                      _Action(
                        palette: p,
                        icon: Icons.open_in_new_rounded,
                        tooltip: 'Open file',
                        onTap: widget.onOpen,
                      ),
                      _Action(
                        palette: p,
                        icon: Icons.folder_open_rounded,
                        tooltip: 'Show in folder',
                        onTap: widget.onReveal,
                      ),
                    ],
                    if (isCopyableLink(item.url))
                      _Action(
                        palette: p,
                        icon: _copied ? Icons.check_rounded : Icons.link_rounded,
                        tooltip: _copied ? 'Copied' : 'Copy link',
                        color: _copied ? legible(const Color(0xFF34D399), 0.45) : null,
                        onTap: () => unawaited(_copyLink()),
                      ),
                    _Action(
                      palette: p,
                      icon: Icons.delete_outline_rounded,
                      tooltip: 'Remove from list',
                      onTap: widget.onRemove,
                    ),
                  ],
                ],
              ),
              if (downloading || paused) ...[
                const SizedBox(height: 12),
                _Progress(palette: p, item: item, paused: paused),
              ] else if (failed || cancelled) ...[
                const SizedBox(height: 10),
                _StatusPill(
                  icon: failed ? Icons.error_outline_rounded : Icons.block_rounded,
                  color: failed ? legible(const Color(0xFFFB7185), 0.5) : p.muted,
                  text: failed
                      ? (item.errorMessage ?? 'The download did not finish.')
                      : 'Cancelled',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.palette, required this.item, this.paused = false});

  final BrowserPalette palette;
  final DownloadItem item;

  /// A paused transfer shows a still, muted bar and no speed or time left.
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final known = item.totalBytes > 0;
    final eta = paused
        ? null
        : formatEta(
            downloadedBytes: item.downloadedBytes,
            totalBytes: item.totalBytes,
            bytesPerSecond: item.speedBytesPerSec,
          );
    final barColor = paused ? p.muted : p.accent;
    final detail = [
      if (paused) 'Paused',
      known
          ? '${formatFileSize(item.downloadedBytes)} of ${formatFileSize(item.totalBytes)}'
          : formatFileSize(item.downloadedBytes),
      if (!paused && item.speedBytesPerSec >= 1) formatSpeed(item.speedBytesPerSec),
      ?eta,
    ].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 7,
            child: known
                ? TweenAnimationBuilder<double>(
                    tween: Tween(end: item.progress),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => Stack(
                      // Expand, or the stack shrinks to the filled part and the
                      // track behind it shrinks with it.
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: p.ink.withValues(alpha: 0.12)),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: value.clamp(0.0, 1.0),
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    barColor,
                                    Color.lerp(barColor, Colors.white, 0.35)!,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : paused
                ? ColoredBox(color: p.ink.withValues(alpha: 0.12))
                : LinearProgressIndicator(
                    backgroundColor: p.ink.withValues(alpha: 0.10),
                    color: p.accent,
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
            ),
            if (known)
              Text(
                '${(item.progress * 100).round()}%',
                style: TextStyle(
                  color: barColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: color.withValues(alpha: 0.14),
          border: Border.all(color: color.withValues(alpha: 0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });

  final BrowserPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      splashRadius: 20,
      icon: Icon(icon, size: 20, color: color ?? palette.muted),
      hoverColor: palette.ink.withValues(alpha: 0.10),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.palette,
    required this.nothingAtAll,
    required this.onNew,
    required this.onClearSearch,
  });

  final BrowserPalette palette;
  final bool nothingAtAll;
  final VoidCallback onNew;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.accent.withValues(alpha: 0.30),
                  p.accent.withValues(alpha: 0.06),
                ],
              ),
              border: Border.all(color: p.accent.withValues(alpha: 0.30)),
            ),
            child: Icon(
              nothingAtAll ? Icons.download_done_rounded : Icons.search_off_rounded,
              size: 40,
              color: p.accent,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            nothingAtAll ? 'No downloads yet' : 'No downloads match',
            style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            nothingAtAll
                ? 'Files you download show up here with live speed and time left.'
                : 'Try a different word, or clear the filters.',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 18),
          nothingAtAll
              ? FilledButton.icon(
                  onPressed: onNew,
                  icon: const Icon(Icons.add_link_rounded, size: 18),
                  label: const Text('Download from a link'),
                )
              : OutlinedButton(
                  onPressed: onClearSearch,
                  child: const Text('Clear search and filters'),
                ),
        ],
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast({required this.palette, required this.text});

  final BrowserPalette palette;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: p.ink.withValues(alpha: 0.10),
        border: Border.all(color: p.ink.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 17, color: p.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: p.ink, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
