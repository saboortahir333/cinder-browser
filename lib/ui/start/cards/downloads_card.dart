import 'package:flutter/material.dart';

import 'package:saboor_browser/models/download_item.dart';
import 'package:saboor_browser/ui/start/cards/card_row.dart';
import 'package:saboor_browser/ui/start/cards/home_card.dart';

/// The three newest downloads, with a progress bar on the ones still running.
/// Tapping one shows it in its folder; the footer opens the Downloads window.
class DownloadsCard extends StatelessWidget {
  const DownloadsCard({
    super.key,
    required this.items,
    required this.onReveal,
    required this.onOpenAll,
    this.onHide,
  });

  final List<DownloadItem> items;
  final void Function(DownloadItem item) onReveal;
  final VoidCallback onOpenAll;
  final VoidCallback? onHide;

  static const int maxShown = 3;

  static String statusText(DownloadItem d) {
    switch (d.status) {
      case DownloadStatus.queued:
        return 'Waiting';
      case DownloadStatus.downloading:
        return d.totalBytes > 0
            ? '${(d.progress * 100).round()}%'
            : 'Downloading';
      case DownloadStatus.paused:
        return d.totalBytes > 0
            ? 'Paused · ${(d.progress * 100).round()}%'
            : 'Paused';
      case DownloadStatus.completed:
        return 'Completed';
      case DownloadStatus.failed:
        return 'Failed';
      case DownloadStatus.cancelled:
        return 'Cancelled';
    }
  }

  @override
  Widget build(BuildContext context) {
    final newest = [...items]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final shown = newest.take(maxShown).toList();
    return HomeCard(
      title: 'Downloads',
      onHide: onHide,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in shown)
            CardRow(
              semanticLabel: '${d.filename}, ${statusText(d)}',
              title: d.filename,
              subtitle: statusText(d),
              leading: Icon(
                d.status == DownloadStatus.failed
                    ? Icons.error_outline_rounded
                    : Icons.insert_drive_file_outlined,
                size: 22,
                color: const Color(0xCCFFFFFF),
              ),
              below:
                  d.status == DownloadStatus.downloading ||
                      d.status == DownloadStatus.paused
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        // No known size: an indeterminate bar rather than 0 %.
                        value: d.totalBytes > 0 ? d.progress : null,
                        minHeight: 3,
                        color: Colors.white,
                        backgroundColor: const Color(0x33FFFFFF),
                      ),
                    )
                  : null,
              onTap: () => onReveal(d),
            ),
          CardRow(
            semanticLabel: 'All downloads',
            title: 'All downloads',
            leading: const Icon(
              Icons.download_rounded,
              size: 22,
              color: Color(0xCCFFFFFF),
            ),
            onTap: onOpenAll,
          ),
        ],
      ),
    );
  }
}
