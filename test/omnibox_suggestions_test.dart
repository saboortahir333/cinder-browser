import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/browser/search_engines.dart';
import 'package:saboor_browser/models/fuzzy_suggestion.dart';
import 'package:saboor_browser/services/search_suggest_service.dart';

List<FuzzySuggestion> run(
  String q, {
  List<Map<String, dynamic>> history = const [],
  List<Map<String, dynamic>> bookmarks = const [],
  List<Map<String, dynamic>> searches = const [],
  List<String> remote = const [],
  SearchEngine? engine,
}) => FuzzySearchEngine.getSuggestions(
  query: q,
  bookmarks: bookmarks,
  history: history,
  searchHistory: searches,
  remote: remote,
  engine: engine,
);

void main() {
  test('a typed address is offered as a site to visit, first', () {
    final r = run('fast.com');
    expect(r.first.type, FuzzySuggestionType.url);
    expect(r.first.url, 'https://fast.com');
    expect(r.first.fillText, 'fast.com');
  });

  test('plain words offer a search with the chosen engine, first', () {
    final r = run('flutter widgets', engine: SearchEngines.duckDuckGo);
    expect(r.first.type, FuzzySuggestionType.webSearch);
    expect(r.first.title, contains('DuckDuckGo'));
    expect(r.first.url, startsWith('https://duckduckgo.com/?q='));
  });

  test('a few letters complete to well-known sites', () {
    final r = run('fast');
    expect(r.any((s) => s.url == 'https://fast.com'), isTrue);
    final yt = run('youtu');
    expect(yt.any((s) => s.url == 'https://www.youtube.com'), isTrue);
  });

  test('history and bookmarks are listed with their own address', () {
    final r = run(
      'docs',
      history: [
        {'title': 'Flutter docs', 'url': 'https://docs.flutter.dev/'},
      ],
      bookmarks: [
        {'title': 'My docs', 'url': 'https://example.org/docs'},
      ],
    );
    expect(r.map((s) => s.url), containsAll(['https://docs.flutter.dev/', 'https://example.org/docs']));
    expect(r.any((s) => s.type == FuzzySuggestionType.bookmark), isTrue);
    expect(r.any((s) => s.type == FuzzySuggestionType.history), isTrue);
  });

  test('live search suggestions are added as searches, deduplicated, capped', () {
    final r = run('weather', remote: ['weather today', 'weather tomorrow', 'weather']);
    final remote = r.where((s) => s.fill == 'weather today' || s.fill == 'weather tomorrow').toList();
    expect(remote, hasLength(2));
    expect(remote.first.type, FuzzySuggestionType.webSearch);
    expect(remote.first.url, startsWith('https://www.google.com/search?q=weather'));
    expect(r.length <= 8, isTrue);
    // The typed text is not repeated as a suggestion of itself.
    expect(r.where((s) => s.fill == 'weather').length, 1);
  });

  test('blocked input never produces a typed row', () {
    final r = run('javascript:alert(1)');
    expect(r.where((s) => s.url.startsWith('javascript')), isEmpty);
  });

  test('suggest response parsing is strict and bounded', () {
    expect(SearchSuggestService.parse('["q",["a","b","a"]]'), ['a', 'b']);
    expect(SearchSuggestService.parse('["q",[{"phrase":"x"},1,null,"y"]]'), ['x', 'y']);
    expect(SearchSuggestService.parse('not json'), isEmpty);
    expect(SearchSuggestService.parse('{"a":1}'), isEmpty);
    final many = '["q",[${List.generate(50, (i) => '"s$i"').join(',')}]]';
    expect(SearchSuggestService.parse(many).length, SearchSuggestService.maxResults);
  });

  test('suggest URLs are https, encoded, and absent for custom engines', () {
    final u = SearchEngines.google.suggestUri('a b&c=d')!;
    expect(u.scheme, 'https');
    expect(u.queryParameters['q'], 'a b&c=d');
    expect(SearchEngines.google.suggestUri(''), isNull);
    const custom = SearchEngine(id: 'custom', name: 'X', template: 'https://x.test/?q=%s', isCustom: true);
    expect(custom.suggestUri('hello'), isNull);
  });
}
