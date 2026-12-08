import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/diagnostics/cdp_memory.dart';

import 'support/fake_cdp.dart';

Map<String, dynamic> _metrics({num heap = 10, num total = 20, num nodes = 30, num docs = 2}) => {
  'metrics': [
    {'name': 'JSHeapUsedSize', 'value': heap},
    {'name': 'JSHeapTotalSize', 'value': total},
    {'name': 'Nodes', 'value': nodes},
    {'name': 'Documents', 'value': docs},
    {'name': 'Timestamp', 'value': 1.5},
  ],
};

void main() {
  group('CdpMemory.sample', () {
    test('reads one page per tab connection, keeping the host only', () async {
      final a = FakeCdp()..replies['Performance.getMetrics'] = _metrics(heap: 1000, total: 2000, nodes: 77, docs: 3);
      final b = FakeCdp()..replies['Performance.getMetrics'] = _metrics(heap: 5, total: 6, nodes: 7, docs: 1);

      final tabs = await CdpMemory.sample([
        MemoryTarget(id: 'tab-a', url: 'https://user:pw@shop.example.com/cart?token=secret', transport: a),
        MemoryTarget(id: 'tab-b', url: 'http://localhost:3000/x', transport: b),
      ]);

      expect(tabs.map((t) => t.targetId), ['tab-a', 'tab-b']);
      expect(tabs.map((t) => t.host), ['shop.example.com', 'localhost']);
      expect(tabs[0].jsHeapUsedBytes, 1000);
      expect(tabs[0].jsHeapTotalBytes, 2000);
      expect(tabs[0].domNodes, 77);
      expect(tabs[0].documents, 3);
      expect(tabs[1].jsHeapUsedBytes, 5);
      expect(tabs.map((t) => t.toJson().toString()).join(), isNot(contains('secret')));
    });

    test('turns the metric on for the read and off again after', () async {
      final cdp = FakeCdp()..replies['Performance.getMetrics'] = _metrics();
      await CdpMemory.sample([MemoryTarget(id: 't', url: 'https://a.com/', transport: cdp)]);
      expect(cdp.calls.map((c) => c.method), [
        'Performance.enable',
        'Performance.getMetrics',
        'Performance.disable',
      ]);
      expect(cdp.calls.every((c) => c.session == null), isTrue);
    });

    test('does not close the connection it was lent', () async {
      final cdp = FakeCdp()..replies['Performance.getMetrics'] = _metrics();
      await CdpMemory.sample([MemoryTarget(id: 't', url: 'https://a.com/', transport: cdp)]);
      expect(cdp.isOpen, isTrue);
    });

    test('nothing to sample gives an empty list', () async {
      expect(await CdpMemory.sample(const []), isEmpty);
    });

    test('skips a closed connection and non-page addresses', () async {
      final closed = FakeCdp()..open = false;
      final fine = FakeCdp()..replies['Performance.getMetrics'] = _metrics();
      final tabs = await CdpMemory.sample([
        MemoryTarget(id: 'closed', url: 'https://a.com/', transport: closed),
        MemoryTarget(id: 'dev', url: 'devtools://devtools/x', transport: FakeCdp()),
        MemoryTarget(id: 'fine', url: 'https://b.com/', transport: fine),
      ]);
      expect(tabs.map((t) => t.targetId), ['fine']);
      expect(closed.calls, isEmpty);
    });

    test('one failing tab does not hide the others', () async {
      final bad = FakeCdp()..failures.add('Performance.getMetrics');
      final good = FakeCdp()..replies['Performance.getMetrics'] = _metrics();
      final tabs = await CdpMemory.sample([
        MemoryTarget(id: 'bad', url: 'https://a.com/', transport: bad),
        MemoryTarget(id: 'good', url: 'https://b.com/', transport: good),
      ]);
      expect(tabs.map((t) => t.targetId), ['good']);
      expect(bad.of('Performance.disable'), hasLength(1), reason: 'cleans up after a failed read');
    });

    test('a hung tab times out alone', () async {
      final hung = FakeCdp()..hangs.add('Performance.getMetrics');
      final good = FakeCdp()..replies['Performance.getMetrics'] = _metrics();
      final tabs = await CdpMemory.sample([
        MemoryTarget(id: 'hung', url: 'https://a.com/', transport: hung),
        MemoryTarget(id: 'good', url: 'https://b.com/', transport: good),
      ], timeout: const Duration(milliseconds: 60));
      expect(tabs.map((t) => t.targetId), ['good']);
    });

    test('missing metrics read as zero rather than failing', () async {
      final cdp = FakeCdp()..replies['Performance.getMetrics'] = {'metrics': <Object>[]};
      final tabs = await CdpMemory.sample([MemoryTarget(id: 't', url: 'https://a.com/', transport: cdp)]);
      expect(tabs.single.jsHeapUsedBytes, 0);
      expect(tabs.single.domNodes, 0);
    });
  });
}
