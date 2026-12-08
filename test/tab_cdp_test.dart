import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/rendering/cdp_connection.dart';
import 'package:saboor_browser/rendering/tab_cdp.dart';

import 'support/fake_cdp.dart';

void main() {
  late List<FakeCdp> made;
  late int attaches;
  late Future<CdpTransport> Function() attach;

  setUp(() {
    made = [];
    attaches = 0;
    attach = () async {
      attaches++;
      final t = FakeCdp();
      made.add(t);
      return t;
    };
  });

  test('attaches on first use and reuses the connection after', () async {
    final tab = TabCdp(() => attach());
    final a = await tab.acquire();
    final b = await tab.acquire();
    expect(a, isNotNull);
    expect(identical(a, b), isTrue);
    expect(attaches, 1);
  });

  test('attaches nothing until asked', () {
    TabCdp(() => attach());
    expect(attaches, 0);
  });

  test('concurrent callers share one attach', () async {
    final tab = TabCdp(() => attach());
    final all = await Future.wait([tab.acquire(), tab.acquire(), tab.acquire()]);
    expect(attaches, 1);
    expect(all.toSet(), hasLength(1));
  });

  test('re-attaches after the connection closed itself', () async {
    final tab = TabCdp(() => attach());
    final first = await tab.acquire();
    await first!.close();
    final second = await tab.acquire();
    expect(attaches, 2);
    expect(identical(first, second), isFalse);
    expect(second!.isOpen, isTrue);
  });

  test('a failed attach gives null and the next call tries again', () async {
    var fail = true;
    final tab = TabCdp(() async {
      if (fail) throw StateError('webview not ready');
      return attach();
    });
    expect(await tab.acquire(), isNull);
    fail = false;
    expect(await tab.acquire(), isNotNull);
  });

  test('release closes the connection and the next use attaches fresh', () async {
    final tab = TabCdp(() => attach());
    final first = await tab.acquire();
    await tab.release();
    expect(first!.isOpen, isFalse);
    final second = await tab.acquire();
    expect(identical(first, second), isFalse);
    expect(second!.isOpen, isTrue);
  });

  test('release with nothing attached is harmless', () async {
    final tab = TabCdp(() => attach());
    await tab.release();
    await tab.release();
    expect(attaches, 0);
  });

  test('release during an attach closes the late connection and returns null', () async {
    final gate = Completer<CdpTransport>();
    var calls = 0;
    final tab = TabCdp(() {
      calls++;
      return calls == 1 ? gate.future : attach();
    });
    final pending = tab.acquire();
    await tab.release(); // the tab went to sleep mid-attach
    final late = FakeCdp();
    gate.complete(late);
    expect(await pending, isNull);
    expect(late.isOpen, isFalse);

    final fresh = await tab.acquire(); // a woken tab attaches again
    expect(fresh, isNotNull);
    expect(identical(fresh, late), isFalse);
  });
}
