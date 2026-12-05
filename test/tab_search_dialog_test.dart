import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/tabs/tab_search_dialog.dart';
import 'package:saboor_browser/utils/tab_search.dart';

final _t0 = DateTime(2026, 12, 4, 12);

TabSearchEntry tab(
  String id,
  String title,
  String url, {
  int minutesAgo = 0,
  bool pinned = false,
  bool sleeping = false,
  bool current = false,
  String? group,
}) => TabSearchEntry(
  id: id,
  title: title,
  url: url,
  lastActive: _t0.subtract(Duration(minutes: minutesAgo)),
  pinned: pinned,
  sleeping: sleeping,
  current: current,
  groupName: group,
);

List<TabSearchEntry> sample() => [
  tab('gh', 'Issues · acme/app', 'https://github.com/acme/app/issues', minutesAgo: 30),
  tab('mail', 'Inbox (3) - Mail', 'https://mail.example.com/u/0/', minutesAgo: 5, current: true),
  tab('docs', 'Flutter documentation', 'https://docs.flutter.dev/', minutesAgo: 60),
  tab('news', 'Dawn News', 'https://www.dawn.com/', minutesAgo: 10),
];

class _Harness {
  _Harness(this.tabs);

  List<TabSearchEntry> tabs;
  final selected = <String>[];
  final closedTabs = <String>[];
  int dismissed = 0;

  void _close(String id) {
    closedTabs.add(id);
    tabs = [
      for (final t in tabs)
        if (t.id != id) t,
    ];
  }

  Widget panel(BrowserPalette palette) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
          child: TabSearchPanel(
            palette: palette,
            entries: () => List.of(tabs),
            onSelect: selected.add,
            onCloseTab: _close,
            onClose: () => dismissed++,
          ),
        ),
      ),
    ),
  );

  Widget host(BrowserPalette palette) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showTabSearch(
              context,
              palette: palette,
              entries: () => List.of(tabs),
              onSelect: selected.add,
              onCloseTab: _close,
            ),
            child: const Text('open'),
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
  Size size = const Size(1100, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(h.panel(palette ?? kPalettes[1]));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump();
  }
}

Future<void> _enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pump();
}

/// The label of the highlighted row, or null if none.
String? _highlighted(WidgetTester tester) {
  final rows = tester
      .widgetList<Semantics>(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.selected == true &&
              (w.properties.label ?? '').isNotEmpty,
        ),
      )
      .toList();
  if (rows.isEmpty) return null;
  expect(rows, hasLength(1), reason: 'only one row can be highlighted');
  return rows.single.properties.label;
}

/// Titles of the rows, top to bottom.
List<String> _titles(WidgetTester tester, List<TabSearchEntry> all) {
  final found = <(double, String)>[];
  for (final e in all) {
    final f = find.text(e.displayTitle);
    if (f.evaluate().isNotEmpty) found.add((tester.getTopLeft(f.first).dy, e.displayTitle));
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final f in found) f.$2];
}

void main() {
  group('the list', () {
    testWidgets('shows every tab, most recently used first, with a count', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      expect(find.text('4 open tabs'), findsOneWidget);
      expect(_titles(tester, h.tabs), [
        'Inbox (3) - Mail',
        'Dawn News',
        'Issues · acme/app',
        'Flutter documentation',
      ]);
      expect(find.text('dawn.com'), findsOneWidget);
      expect(find.text('github.com/acme/app/issues'), findsOneWidget);
    });

    testWidgets('the search field is focused and ready to type', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
      expect(find.text('Search tabs'), findsOneWidget);
    });

    testWidgets('a single tab is counted in the singular', (tester) async {
      final h = _Harness([tab('a', 'Only', 'https://only.test')]);
      await _show(tester, h);
      expect(find.text('1 open tab'), findsOneWidget);
    });

    testWidgets('badges show the current, pinned, asleep and grouped tabs', (tester) async {
      final h = _Harness([
        tab('a', 'Alpha', 'https://a.test', current: true, minutesAgo: 1),
        tab('b', 'Beta', 'https://b.test', pinned: true, minutesAgo: 2),
        tab('c', 'Gamma', 'https://c.test', sleeping: true, minutesAgo: 3),
        tab('d', 'Delta', 'https://d.test', group: 'Holiday', minutesAgo: 4),
      ]);
      await _show(tester, h);
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('Pinned'), findsOneWidget);
      expect(find.text('Asleep'), findsOneWidget);
      expect(find.text('Holiday'), findsOneWidget);
    });

    testWidgets('a tab with no title shows its site, a blank one "New tab"', (tester) async {
      final h = _Harness([
        tab('a', '', 'https://www.example.org/x', minutesAgo: 1),
        tab('b', '', '', minutesAgo: 2),
      ]);
      await _show(tester, h);
      expect(find.text('example.org'), findsOneWidget);
      expect(find.text('New tab'), findsOneWidget);
    });
  });

  group('searching', () {
    testWidgets('typing narrows the list and updates the count', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'dawn');
      expect(find.text('Dawn News'), findsOneWidget);
      expect(find.text('Flutter documentation'), findsNothing);
      expect(find.text('1 of 4 tabs'), findsOneWidget);
    });

    testWidgets('clearing the search brings every tab back', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'dawn');
      await _type(tester, '');
      expect(find.text('4 open tabs'), findsOneWidget);
      expect(find.text('Flutter documentation'), findsOneWidget);
    });

    testWidgets('a search with no match explains it and Enter does nothing', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'zzzz');
      expect(find.text('No tab matches “zzzz”.'), findsOneWidget);
      await _enter(tester);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(h.selected, isEmpty);
      // Typing still works afterwards.
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
      await _type(tester, 'flutter');
      expect(find.text('Flutter documentation'), findsOneWidget);
    });

    testWidgets('a very long query is shortened in the message', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'q' * 500);
      expect(find.textContaining('No tab matches'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no tabs at all says so', (tester) async {
      final h = _Harness([]);
      await _show(tester, h);
      expect(find.text('No open tabs.'), findsOneWidget);
      expect(find.text('0 open tabs'), findsOneWidget);
      await _enter(tester);
      expect(h.selected, isEmpty);
    });
  });

  group('keyboard', () {
    testWidgets('the first result is highlighted and Enter opens it', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      expect(_highlighted(tester), startsWith('Inbox (3) - Mail'));
      await _enter(tester);
      expect(h.selected, ['mail']);
    });

    testWidgets('Arrow Down and Up move the highlight, Enter opens that one', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_highlighted(tester), startsWith('Dawn News'));
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_highlighted(tester), startsWith('Issues'));
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_highlighted(tester), startsWith('Dawn News'));
      await _enter(tester);
      expect(h.selected, ['news']);
    });

    testWidgets('the highlight wraps at both ends', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_highlighted(tester), startsWith('Flutter documentation'));
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_highlighted(tester), startsWith('Inbox (3) - Mail'));
    });

    testWidgets('typing puts the highlight back on the first match', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown, 3);
      expect(_highlighted(tester), startsWith('Flutter'));
      await _type(tester, 'o');
      final first = searchTabs(h.tabs, 'o').first.displayTitle;
      expect(_highlighted(tester), startsWith(first));
    });

    testWidgets('Enter on a search opens the best match for it', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'flutter');
      await _enter(tester);
      expect(h.selected, ['docs']);
    });

    testWidgets('Escape closes once', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(h.dismissed, 1);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(h.dismissed, 1, reason: 'a second press must not close again');
    });

    testWidgets('Enter pressed twice opens the tab only once', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _enter(tester);
      await _enter(tester);
      expect(h.selected, hasLength(1));
    });

    testWidgets('arrow keys on an empty list do nothing and do not throw', (tester) async {
      final h = _Harness([]);
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown, 2);
      await _press(tester, LogicalKeyboardKey.arrowUp, 2);
      await _press(tester, LogicalKeyboardKey.pageDown);
      await _press(tester, LogicalKeyboardKey.pageUp);
      expect(tester.takeException(), isNull);
    });

    testWidgets('typing letters is not eaten by the shortcuts', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      expect(h.dismissed, 0);
      expect(h.selected, isEmpty);
    });
  });

  group('mouse', () {
    testWidgets('clicking a row opens that tab', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await tester.tap(find.text('Flutter documentation'));
      await tester.pump();
      expect(h.selected, ['docs']);
    });

    testWidgets('hovering a row highlights it', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      await g.moveTo(tester.getCenter(find.text('Flutter documentation')));
      await tester.pump();
      expect(_highlighted(tester), startsWith('Flutter documentation'));
    });

    testWidgets('the close button closes the tab and keeps the others', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await tester.tap(find.byTooltip('Close tab').at(1)); // Dawn News
      await tester.pump();
      expect(h.closedTabs, ['news']);
      expect(h.selected, isEmpty, reason: 'closing must not also open the tab');
      expect(find.text('Dawn News'), findsNothing);
      expect(find.text('Inbox (3) - Mail'), findsOneWidget);
      expect(find.text('3 open tabs'), findsOneWidget);
      expect(_highlighted(tester), isNotNull);
    });

    testWidgets('closing the last row keeps the highlight on a real row', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowUp); // last row
      await tester.tap(find.byTooltip('Close tab').last);
      await tester.pump();
      expect(find.text('Flutter documentation'), findsNothing);
      expect(_highlighted(tester), startsWith('Issues'));
      await _enter(tester);
      expect(h.selected, ['gh']);
    });

    testWidgets('closing every tab ends on the empty message', (tester) async {
      final h = _Harness([tab('a', 'A', 'https://a.test'), tab('b', 'B', 'https://b.test')]);
      await _show(tester, h);
      await tester.tap(find.byTooltip('Close tab').first);
      await tester.pump();
      await tester.tap(find.byTooltip('Close tab').first);
      await tester.pump();
      expect(find.text('No open tabs.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing a tab while a search is typed keeps the search', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await _type(tester, 'a'); // matches several
      final before = searchTabs(h.tabs, 'a').length;
      expect(before, greaterThan(1));
      await tester.tap(find.byTooltip('Close tab').first);
      await tester.pump();
      expect(searchTabs(h.tabs, 'a').length, before - 1);
      expect(find.text('${before - 1} of 3 tabs'), findsOneWidget);
    });

    Widget slowPanel(
      List<TabSearchEntry> Function() entries,
      Future<void> Function(String id) onCloseTab,
    ) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
            child: TabSearchPanel(
              palette: kPalettes[1],
              entries: entries,
              onSelect: (_) {},
              onCloseTab: onCloseTab,
              onClose: () {},
            ),
          ),
        ),
      ),
    );

    testWidgets('closing the only tab refreshes again once a new one is opened', (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gate = Completer<void>();
      var tabs = [tab('a', 'Old page', 'https://old.test')];
      await tester.pumpWidget(
        slowPanel(() => List.of(tabs), (id) async {
          tabs = [];
          await gate.future; // the browser is still opening the replacement
          tabs = [tab('n', 'Fresh blank', 'https://fresh.test')];
        }),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Close tab'));
      await tester.pump();
      expect(find.text('No open tabs.'), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Fresh blank'), findsOneWidget);
      expect(find.text('No open tabs.'), findsNothing);
    });

    testWidgets('a close that fails does not crash the list', (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tabs = [tab('a', 'Stubborn', 'https://s.test')];
      await tester.pumpWidget(
        slowPanel(() => List.of(tabs), (id) async => throw StateError('nope')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Close tab'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Stubborn'), findsOneWidget);
    });

    testWidgets('the panel closing while a tab is still closing does not crash', (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gate = Completer<void>();
      final tabs = [tab('a', 'Slow', 'https://s.test')];
      await tester.pumpWidget(slowPanel(() => List.of(tabs), (id) => gate.future));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Close tab'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox()); // panel removed
      gate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the close (x) button at the top dismisses', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      await tester.tap(find.byTooltip('Close (Esc)'));
      await tester.pump();
      expect(h.dismissed, 1);
    });
  });

  group('many tabs', () {
    List<TabSearchEntry> many() => [
      for (var i = 0; i < 40; i++)
        tab('t$i', 'Tab ${i.toString().padLeft(2, '0')}', 'https://site$i.test', minutesAgo: i),
    ];

    bool visible(WidgetTester tester, String title) {
      final f = find.text(title);
      if (f.evaluate().isEmpty) return false;
      final list = tester.getRect(find.byType(ListView));
      final r = tester.getRect(f.first);
      return r.top >= list.top - 0.5 && r.bottom <= list.bottom + 0.5;
    }

    testWidgets('moving down keeps the highlighted row on screen', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      for (var i = 1; i <= 30; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        final title = 'Tab ${i.toString().padLeft(2, '0')}';
        expect(_highlighted(tester), startsWith(title));
        expect(visible(tester, title), isTrue, reason: '$title scrolled out of view');
      }
    });

    testWidgets('going up from the top wraps to the last tab and shows it', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_highlighted(tester), startsWith('Tab 39'));
      expect(visible(tester, 'Tab 39'), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_highlighted(tester), startsWith('Tab 00'));
      expect(visible(tester, 'Tab 00'), isTrue);
    });

    testWidgets('moving back up scrolls back', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown, 25);
      await _press(tester, LogicalKeyboardKey.arrowUp, 25);
      expect(_highlighted(tester), startsWith('Tab 00'));
      expect(visible(tester, 'Tab 00'), isTrue);
    });

    testWidgets('Page Down and Page Up jump and stop at the ends', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.pageDown);
      expect(_highlighted(tester), startsWith('Tab 06'));
      await _press(tester, LogicalKeyboardKey.pageDown, 20);
      expect(_highlighted(tester), startsWith('Tab 39'));
      expect(visible(tester, 'Tab 39'), isTrue);
      await _press(tester, LogicalKeyboardKey.pageUp, 20);
      expect(_highlighted(tester), startsWith('Tab 00'));
      expect(visible(tester, 'Tab 00'), isTrue);
    });

    testWidgets('a new search starts at the top of the list', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown, 30);
      await _type(tester, 'tab');
      expect(_highlighted(tester), startsWith('Tab 00'));
      expect(visible(tester, 'Tab 00'), isTrue);
    });

    testWidgets('Enter opens the highlighted tab far down the list', (tester) async {
      final h = _Harness(many());
      await _show(tester, h);
      await _press(tester, LogicalKeyboardKey.arrowDown, 17);
      await _enter(tester);
      expect(h.selected, ['t17']);
    });
  });

  group('as a dialog', () {
    testWidgets('opens over the page, Enter opens the tab and closes it', (tester) async {
      final h = _Harness(sample());
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(TabSearchPanel), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _enter(tester);
      await tester.pumpAndSettle();
      expect(find.byType(TabSearchPanel), findsNothing);
      expect(h.selected, ['news']);
      expect(find.text('open'), findsOneWidget, reason: 'the page underneath must stay');
    });

    testWidgets('Escape closes it and leaves the page underneath alone', (tester) async {
      final h = _Harness(sample());
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(TabSearchPanel), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(h.selected, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('clicking outside closes it', (tester) async {
      final h = _Harness(sample());
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(TabSearchPanel), findsNothing);
      expect(h.selected, isEmpty);
    });

    testWidgets('can be opened again after closing, starting fresh', (tester) async {
      final h = _Harness(sample());
      await tester.pumpWidget(h.host(kPalettes[1]));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byType(TabSearchPanel), findsOneWidget);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
        await _type(tester, 'dawn');
        await _press(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('reads the tabs as they are when it opens', (tester) async {
      final h = _Harness(sample());
      await tester.pumpWidget(h.host(kPalettes[1]));
      h.tabs = [...h.tabs, tab('new', 'Brand new page', 'https://new.test')];
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Brand new page'), findsOneWidget);
    });
  });

  group('accessibility and layout', () {
    testWidgets('rows are described with title, address and state', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = _Harness(sample());
      await _show(tester, h);
      expect(
        find.bySemanticsLabel(RegExp(r'Inbox \(3\) - Mail, mail\.example\.com/u/0, Current')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp(r'Dawn News, dawn\.com')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the close button is reachable by name for every row', (tester) async {
      final h = _Harness(sample());
      await _show(tester, h);
      expect(find.byTooltip('Close tab'), findsNWidgets(4));
    });

    testWidgets('fits a narrow window with long titles and no overflow', (tester) async {
      final h = _Harness([
        tab(
          'a',
          'A very long page title ' * 12,
          'https://example.com/${'path/' * 40}',
          pinned: true,
          sleeping: true,
          group: 'A group with a long name',
          minutesAgo: 1,
        ),
        tab('b', 'Short', 'https://b.test', minutesAgo: 2),
      ]);
      await _show(tester, h, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      expect(find.text('Short'), findsOneWidget);
    });

    testWidgets('fits a short window', (tester) async {
      final h = _Harness([
        for (var i = 0; i < 20; i++) tab('t$i', 'Tab $i', 'https://s$i.test', minutesAgo: i),
      ]);
      await _show(tester, h, size: const Size(900, 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders in every theme without errors', (tester) async {
      for (final palette in [...kPalettes, kPrivatePalette]) {
        final h = _Harness(sample());
        await _show(tester, h, palette: palette);
        expect(find.text('Dawn News'), findsOneWidget, reason: palette.id);
        expect(tester.takeException(), isNull, reason: palette.id);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('works with text scaled up', (tester) async {
      final h = _Harness(sample());
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: h.panel(kPalettes[1]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Dawn News'), findsOneWidget);
    });
  });
}
