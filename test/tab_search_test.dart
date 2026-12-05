import 'package:flutter_test/flutter_test.dart';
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

List<String> ids(List<TabSearchEntry> r) => [for (final e in r) e.id];

void main() {
  final tabs = [
    tab('gh', 'Issues · acme/app', 'https://github.com/acme/app/issues', minutesAgo: 30),
    tab('mail', 'Inbox (3) - Mail', 'https://mail.example.com/u/0/', minutesAgo: 5),
    tab('docs', 'Flutter documentation', 'https://docs.flutter.dev/', minutesAgo: 60),
    tab('news', 'Dawn News', 'https://www.dawn.com/', minutesAgo: 10),
    tab('blank', '', '', minutesAgo: 1),
  ];

  group('empty query', () {
    test('lists every tab, most recently used first', () {
      expect(ids(searchTabs(tabs, '')), ['blank', 'mail', 'news', 'gh', 'docs']);
    });

    test('blank or whitespace is the same as empty', () {
      expect(ids(searchTabs(tabs, '   ')), ids(searchTabs(tabs, '')));
      expect(ids(searchTabs(tabs, '\t \n')), hasLength(5));
    });

    test('equal recency keeps the strip order', () {
      final same = [
        tab('a', 'A', 'https://a.test'),
        tab('b', 'B', 'https://b.test'),
        tab('c', 'C', 'https://c.test'),
      ];
      expect(ids(searchTabs(same, '')), ['a', 'b', 'c']);
    });

    test('no tabs gives no results', () {
      expect(searchTabs(const [], ''), isEmpty);
      expect(searchTabs(const [], 'x'), isEmpty);
    });
  });

  group('matching', () {
    test('finds by title, ignoring case', () {
      expect(ids(searchTabs(tabs, 'FLUTTER')), ['docs']);
      expect(ids(searchTabs(tabs, 'dawn')), ['news']);
    });

    test('finds by the site name', () {
      expect(ids(searchTabs(tabs, 'github')), ['gh']);
      expect(ids(searchTabs(tabs, 'mail.example')), ['mail']);
    });

    test('finds by a part of the address', () {
      expect(ids(searchTabs(tabs, 'acme/app')), ['gh']);
      expect(ids(searchTabs(tabs, 'u/0')), ['mail']);
    });

    test('every word must match, in any order', () {
      expect(ids(searchTabs(tabs, 'issues github')), ['gh']);
      expect(ids(searchTabs(tabs, 'github issues')), ['gh']);
      expect(searchTabs(tabs, 'issues flutter'), isEmpty);
    });

    test('extra spaces and tabs between words do not matter', () {
      expect(ids(searchTabs(tabs, '  issues    github  ')), ['gh']);
    });

    test('no match gives an empty list', () {
      expect(searchTabs(tabs, 'zzzz'), isEmpty);
    });

    test('a pasted address finds the tab', () {
      expect(ids(searchTabs(tabs, 'https://www.dawn.com/')), ['news']);
      expect(ids(searchTabs(tabs, 'www.dawn')), ['news']);
      expect(ids(searchTabs(tabs, 'https://github.com/acme/app')), ['gh']);
    });

    test('"https://" or "www." on its own does not hide every tab', () {
      expect(ids(searchTabs(tabs, 'https://')), hasLength(5));
      expect(ids(searchTabs(tabs, 'dawn https://')), ['news']);
    });

    test('a new tab is found as "new tab"', () {
      expect(ids(searchTabs(tabs, 'new tab')), ['blank']);
    });

    test('a tab with no title is found by its site', () {
      final r = searchTabs([tab('x', '', 'https://www.example.org/page')], 'example');
      expect(ids(r), ['x']);
      expect(r.single.displayTitle, 'example.org');
    });

    test('group names are searchable', () {
      final r = searchTabs([
        tab('a', 'Plan', 'https://a.test', group: 'Holiday'),
        tab('b', 'Other', 'https://b.test'),
      ], 'holiday');
      expect(ids(r), ['a']);
    });

    test('letters outside English match too', () {
      final intl = [
        tab('cafe', 'Café Menu', 'https://cafe.test'),
        tab('urdu', 'اردو خبریں', 'https://urdu.test'),
        tab('jp', '東京の天気', 'https://tenki.test'),
      ];
      expect(ids(searchTabs(intl, 'café')), ['cafe']);
      expect(ids(searchTabs(intl, 'خبریں')), ['urdu']);
      expect(ids(searchTabs(intl, '東京')), ['jp']);
    });

    test('characters that mean something in patterns are just text', () {
      final odd = [
        tab('cpp', 'C++ (20) [draft] guide', 'https://cpp.test'),
        tab('q', 'What is *this*?', 'https://q.test/?a=b'),
      ];
      expect(ids(searchTabs(odd, 'c++')), ['cpp']);
      expect(ids(searchTabs(odd, '(20)')), ['cpp']);
      expect(ids(searchTabs(odd, '[draft]')), ['cpp']);
      expect(ids(searchTabs(odd, '*this*')), ['q']);
      expect(ids(searchTabs(odd, r'\')), isEmpty);
      expect(ids(searchTabs(odd, '.*')), isEmpty);
      expect(ids(searchTabs(odd, '?a=b')), ['q']);
    });
  });

  group('ranking', () {
    test('title start beats word start beats site beats middle beats address', () {
      final r = searchTabs([
        tab('addr', 'Zebra', 'https://z.test/tab-notes'),
        tab('host', 'Zebra', 'https://notes.test/'),
        tab('mid', 'Mynotes', 'https://m.test'),
        tab('word', 'My notes', 'https://w.test'),
        tab('start', 'Notes for later', 'https://s.test'),
      ], 'notes');
      expect(ids(r), ['start', 'word', 'host', 'mid', 'addr']);
    });

    test('a better match wins over a more recent one', () {
      final r = searchTabs([
        tab('recent', 'Read later: notes', 'https://r.test', minutesAgo: 1),
        tab('exact', 'Notes', 'https://e.test', minutesAgo: 500),
      ], 'notes');
      expect(ids(r), ['exact', 'recent']);
    });

    test('equal matches show the more recent tab first', () {
      final r = searchTabs([
        tab('old', 'Notes A', 'https://a.test', minutesAgo: 100),
        tab('new', 'Notes B', 'https://b.test', minutesAgo: 2),
      ], 'notes');
      expect(ids(r), ['new', 'old']);
    });

    test('searching does not reorder or change the list it was given', () {
      final before = ids(tabs);
      searchTabs(tabs, 'github');
      searchTabs(tabs, '');
      expect(ids(tabs), before);
    });
  });

  group('what is shown', () {
    test('the address drops https, www and a trailing slash', () {
      expect(tab('a', 't', 'https://www.dawn.com/').displayUrl, 'dawn.com');
      expect(tab('a', 't', 'http://example.com/a/b/').displayUrl, 'example.com/a/b');
      expect(tab('a', 't', 'HTTPS://Example.com/Path').displayUrl, 'Example.com/Path');
      expect(tab('a', 't', '').displayUrl, '');
    });

    test('pages without a host have none', () {
      expect(tab('a', 't', 'about:blank').host, '');
      expect(tab('a', 't', 'file:///C:/notes.txt').host, '');
      expect(tab('a', 't', 'not a url').host, '');
    });

    test('the title falls back to the site, then the address, then "New tab"', () {
      expect(tab('a', '  ', 'https://www.example.org/x').displayTitle, 'example.org');
      expect(tab('a', '', 'about:blank').displayTitle, 'about:blank');
      expect(tab('a', '', '').displayTitle, 'New tab');
      expect(tab('a', '  Hello  ', 'https://x.test').displayTitle, 'Hello');
    });
  });

  group('robustness', () {
    test('thousands of tabs and a long query stay fast', () {
      final many = [
        for (var i = 0; i < 5000; i++)
          tab('t$i', 'Page number $i about topic ${i % 17}', 'https://site$i.example/path/$i'),
      ];
      final sw = Stopwatch()..start();
      final r = searchTabs(many, 'page topic 5 number');
      sw.stop();
      expect(r, isNotEmpty);
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });

    test('a hostile, huge query is handled', () {
      final r = searchTabs(tabs, 'a' * 100000);
      expect(r, isEmpty);
    });

    test('odd titles do not throw', () {
      final odd = [
        tab('emoji', '🔥 Hot take 🔥', 'https://x.test'),
        tab('long', 'x' * 20000, 'https://y.test/${'p' * 20000}'),
        tab('ctrl', 'line\nbreak\ttab', 'https://z.test'),
      ];
      expect(ids(searchTabs(odd, '🔥')), ['emoji']);
      expect(ids(searchTabs(odd, 'break')), ['ctrl']);
      expect(searchTabs(odd, 'xxx'), hasLength(1));
    });
  });
}
