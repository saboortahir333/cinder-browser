import 'dart:async';

import 'package:saboor_browser/rendering/cdp_connection.dart';

/// JS heap and DOM size of one open page.
class TabMemory {
  const TabMemory({
    required this.targetId,
    required this.host,
    required this.jsHeapUsedBytes,
    required this.jsHeapTotalBytes,
    required this.domNodes,
    required this.documents,
  });

  final String targetId;

  /// Host name only. The full URL is never kept (it can contain secrets).
  final String host;
  final int jsHeapUsedBytes;
  final int jsHeapTotalBytes;
  final int domNodes;
  final int documents;

  Map<String, Object?> toJson() => {
    'host': host,
    'jsHeapUsedBytes': jsHeapUsedBytes,
    'jsHeapTotalBytes': jsHeapTotalBytes,
    'domNodes': domNodes,
    'documents': documents,
  };
}

/// One open tab to sample: its id, its address (reduced to a host at once) and
/// its own DevTools connection, which the sampler borrows and never closes.
class MemoryTarget {
  const MemoryTarget({
    required this.id,
    required this.url,
    required this.transport,
  });

  final String id;
  final String url;
  final CdpTransport transport;
}

/// Per-tab memory straight from the engine, over each tab's in-process
/// DevTools connection. Read-only: it only calls `Performance.getMetrics`
/// (switching the metric on for the read and off again after).
class CdpMemory {
  CdpMemory._();

  /// Samples every target at once. A tab that is closed, fails or does not
  /// answer within [timeout] is left out; it never hides the others.
  static Future<List<TabMemory>> sample(
    List<MemoryTarget> targets, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final reads = await Future.wait([
      for (final t in targets) _read(t, timeout),
    ]);
    return [
      for (final r in reads)
        if (r != null) r,
    ];
  }

  static Future<TabMemory?> _read(MemoryTarget t, Duration timeout) async {
    if (!t.transport.isOpen || t.url.startsWith('devtools://')) return null;
    try {
      return await _metrics(t).timeout(timeout);
    } catch (_) {
      return null;
    }
  }

  static Future<TabMemory> _metrics(MemoryTarget t) async {
    final cdp = t.transport;
    try {
      await cdp.send('Performance.enable');
      final res = await cdp.send('Performance.getMetrics');
      final metrics = <String, num>{};
      for (final m in (res['metrics'] as List?) ?? const []) {
        if (m is Map && m['name'] is String && m['value'] is num) {
          metrics[m['name'] as String] = m['value'] as num;
        }
      }
      return TabMemory(
        targetId: t.id,
        host: Uri.tryParse(t.url)?.host ?? '',
        jsHeapUsedBytes: (metrics['JSHeapUsedSize'] ?? 0).toInt(),
        jsHeapTotalBytes: (metrics['JSHeapTotalSize'] ?? 0).toInt(),
        domNodes: (metrics['Nodes'] ?? 0).toInt(),
        documents: (metrics['Documents'] ?? 0).toInt(),
      );
    } finally {
      try {
        await cdp.send('Performance.disable');
      } catch (_) {
        // Best effort: the page may already be gone.
      }
    }
  }
}
