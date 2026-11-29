import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_manager.dart';
import 'package:saboor_browser/passwords/password_shell_controller.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/suggestions.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';
import 'package:saboor_browser/security/secret_clipboard.dart';

class _NoClipboard implements SecretClipboard {
  @override
  Future<bool> copy(String secret) async => true;
  @override
  Future<void> clearNow() async {}
  @override
  void dispose() {}
}

String _originOf(String url) {
  final u = Uri.parse(url);
  return '${u.scheme}://${u.host}';
}

class _Tab {
  _Tab(this.id) : bridge = PasswordPageBridge();

  final String id;
  String url = 'https://example.com/login';
  bool active = true;
  double zoom = 1.0;
  final PasswordPageBridge bridge;
  final List<String> scripts = [];
  dynamic reply = {'ok': true, 'u': true, 'p': true};

  TabPasswordContext get ctx => TabPasswordContext(
    tabId: id,
    bridge: bridge,
    url: () => url,
    zoom: () => zoom,
    runScript: (js) async {
      scripts.add(js);
      return reply;
    },
    isActive: () => active,
  );

  Map<String, dynamic> msg(
    String type, [
    Map<String, dynamic> extra = const {},
    String? origin,
    String doc = 'doc1',
  ]) => {
    'cpm': 1,
    't': bridge.token,
    'o': origin ?? _originOf(url),
    'd': doc,
    'm': type,
    ...extra,
  };
}

void main() {
  late PasswordManager manager;
  late PasswordShellController c;
  late _Tab tab;
  final now = DateTime(2026, 1, 1, 12);
  var tick = 1000;

  setUp(() {
    manager = PasswordManager(
      vault: PasswordVault.memory(clock: () => tick++),
      clipboard: _NoClipboard(),
      clock: () => now,
    );
    c = PasswordShellController(manager);
    tab = _Tab('t1');
    c.activeTabChanged('t1');
  });

  tearDown(() => c.dispose());

  Map<String, dynamic> focus(_Tab t, {String kind = 'pass', String flow = 'login'}) =>
      t.msg('focus', {
        'kind': kind,
        'flow': flow,
        'rect': {'x': 10, 'y': 20, 'w': 200, 'h': 24},
      });

  VaultEntry save(String user, String pw, {String origin = 'https://example.com'}) =>
      manager.vault.save(origin: origin, username: user, password: pw).entry!;

  group('suggestions', () {
    test('focusing a login field with saved logins shows them', () {
      save('ann', 'pw');
      expect(c.handleMessage(tab.ctx, focus(tab)), isTrue);
      expect(c.suggestions!.items, hasLength(1));
      expect(c.fieldRect!.y, 20);
      expect(c.suggestionsTabId, 't1');
      // The page is told arrow keys can be used.
      expect(tab.scripts.last, contains('f(true,false)'));
    });

    test('the field rectangle is paired with the tab zoom', () {
      save('ann', 'pw');
      tab.zoom = 1.5;
      c.handleMessage(tab.ctx, focus(tab));
      expect(c.fieldZoom, 1.5);
    });

    test('no saved logins, nothing shown', () {
      c.handleMessage(tab.ctx, focus(tab));
      expect(c.suggestions, isNull);
    });

    test('logins of another site are never shown', () {
      save('x', 'pw', origin: 'https://evil.com');
      c.handleMessage(tab.ctx, focus(tab));
      expect(c.suggestions, isNull);
    });

    test('a background tab does not pop anything up', () {
      save('ann', 'pw');
      tab.active = false;
      expect(c.handleMessage(tab.ctx, focus(tab)), isTrue);
      expect(c.suggestions, isNull);
    });

    test('messages with the wrong token are not ours', () {
      save('ann', 'pw');
      final forged = focus(tab)..['t'] = 'x' * 24;
      expect(c.handleMessage(tab.ctx, forged), isFalse);
      expect(c.suggestions, isNull);
    });

    test('a message claiming another origin is not ours', () {
      save('ann', 'pw');
      final lie = tab.msg(
        'focus',
        {
          'kind': 'pass',
          'flow': 'login',
          'rect': {'x': 1, 'y': 1, 'w': 1, 'h': 1},
        },
        'https://bank.com',
      );
      expect(c.handleMessage(tab.ctx, lie), isFalse);
      expect(c.suggestions, isNull);
    });

    test('dismiss, tab switch, navigation and closing hide the drop-down', () {
      save('ann', 'pw');
      c.handleMessage(tab.ctx, focus(tab));
      c.handleMessage(tab.ctx, tab.msg('dismiss'));
      expect(c.suggestions, isNull);

      c.handleMessage(tab.ctx, focus(tab));
      c.activeTabChanged('t2');
      expect(c.suggestions, isNull);

      c.activeTabChanged('t1');
      c.handleMessage(tab.ctx, focus(tab));
      c.pageNavigated('t1');
      expect(c.suggestions, isNull);

      c.handleMessage(tab.ctx, focus(tab));
      c.tabClosed('t1');
      expect(c.suggestions, isNull);
    });

    test('arrow keys highlight, Enter fills the highlighted login', () async {
      final a = save('ann', 'pw-ann');
      save('bob', 'pw-bob');
      c.handleMessage(tab.ctx, focus(tab));
      c.handleMessage(tab.ctx, tab.msg('key', {'k': 'down'}));
      expect(c.suggestions!.highlight, 0);
      expect(tab.scripts.last, contains('f(true,true)'));
      // The newest saved login ('bob') is first; move on to ann.
      c.handleMessage(tab.ctx, tab.msg('key', {'k': 'down'}));
      expect(c.suggestions!.highlight, 1);
      c.handleMessage(tab.ctx, tab.msg('key', {'k': 'enter'}));
      await Future<void>.delayed(Duration.zero);
      final fill = tab.scripts.firstWhere((s) => s.contains('PASS = '));
      expect(fill, contains('"pw-ann"'));
      expect(manager.vault.byId(a.id)!.usedAt, isNotNull);
      expect(c.suggestions, isNull);
    });

    test('Enter with nothing highlighted fills nothing', () async {
      save('ann', 'pw');
      c.handleMessage(tab.ctx, focus(tab));
      c.handleMessage(tab.ctx, tab.msg('key', {'k': 'enter'}));
      await Future<void>.delayed(Duration.zero);
      expect(tab.scripts.where((s) => s.contains('PASS = ')), isEmpty);
    });
  });

  group('filling', () {
    test('picking a saved login fills it, bound to the page origin', () async {
      final a = save('ann', 'pw-ann');
      c.handleMessage(tab.ctx, focus(tab));
      final outcome = await c.pick(c.suggestions!.items.first);
      expect(outcome, FillOutcome.filled);
      final fill = tab.scripts.firstWhere((s) => s.contains('PASS = '));
      expect(fill, contains('ORIGIN = "https://example.com"'));
      expect(fill, contains('USER = "ann"'));
      expect(manager.vault.byId(a.id)!.usedAt, isNotNull);
    });

    test('never fills a login into a page it does not belong to', () async {
      final evil = save('x', 'secret', origin: 'https://evil.com');
      expect(await c.fillLogin(tab.ctx, evil), FillOutcome.blocked);
      expect(tab.scripts.where((s) => s.contains('secret')), isEmpty);
      // Not on a downgrade either.
      final https = save('y', 'secret2');
      tab.url = 'http://example.com/login';
      expect(await c.fillLogin(tab.ctx, https), FillOutcome.blocked);
      expect(tab.scripts.where((s) => s.contains('secret2')), isEmpty);
    });

    test('the origin is re-read at fill time, not at focus time', () async {
      save('ann', 'pw');
      c.handleMessage(tab.ctx, focus(tab));
      tab.url = 'https://evil.com/'; // navigated while the drop-down was open
      final outcome = await c.pick(c.suggestions!.items.first);
      expect(outcome, FillOutcome.blocked);
      expect(tab.scripts.where((s) => s.contains('PASS = ')), isEmpty);
    });

    test('a page without a form says so and does not count as a use', () async {
      final a = save('ann', 'pw');
      tab.reply = {'ok': false, 'why': 'no-form'};
      final notice = c.notices.first;
      expect(await c.fillLogin(tab.ctx, a), FillOutcome.noForm);
      expect(await notice, contains('find a sign-in form'));
      expect(manager.vault.byId(a.id)!.usedAt, isNull);
    });

    test('a failing page script is a normal "no form", not a crash', () async {
      final a = save('ann', 'pw');
      final broken = TabPasswordContext(
        tabId: 't1',
        bridge: tab.bridge,
        url: () => tab.url,
        zoom: () => 1,
        runScript: (_) async => throw StateError('page navigated'),
        isActive: () => true,
      );
      expect(await c.fillLogin(broken, a), FillOutcome.noForm);
    });

    test('a generated password is filled into new-password fields and remembered', () async {
      c.handleMessage(tab.ctx, focus(tab, kind: 'newpass', flow: 'signup'));
      expect(c.suggestions!.items.single, isA<GeneratePasswordSuggestion>());
      final outcome = await c.pick(c.suggestions!.items.single);
      expect(outcome, FillOutcome.filled);
      final fill = tab.scripts.firstWhere((s) => s.contains('MODE = "new"'));
      final pw = RegExp(r'PASS = "([^"]*)"').firstMatch(fill)!.group(1)!;
      expect(pw.length, 20);
      // Submitting it then offers to save, marked as generated.
      c.handleMessage(
        tab.ctx,
        tab.msg('submit', {
          'flow': 'signup',
          'username': 'new@x.org',
          'password': pw,
          'oldPassword': '',
        }),
      );
      c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 0}, null, 'doc2'));
      expect(c.offer!.generated, isTrue);
      expect(c.offer!.password, pw);
    });
  });

  group('save offers', () {
    void signIn({String user = 'ann', String pw = 'pw-1'}) {
      c.handleMessage(
        tab.ctx,
        tab.msg('submit', {
          'flow': 'login',
          'username': user,
          'password': pw,
          'oldPassword': '',
        }),
      );
      c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 0}, null, 'doc2'));
    }

    test('a successful sign-in offers to save', () {
      signIn();
      expect(c.offer!.username, 'ann');
      expect(c.visibleOffer, isNotNull);
    });

    test('Save stores the login (edited values win) and says so', () async {
      signIn();
      final notice = c.notices.first;
      c.acceptOffer('ann@work', 'edited-pw');
      expect(await notice, 'Password saved.');
      expect(
        manager.vault.findLogin('https://example.com', 'ann@work')!.password,
        'edited-pw',
      );
      expect(c.offer, isNull);
    });

    test('Update changes the existing login', () async {
      final a = save('ann', 'old');
      signIn(pw: 'new');
      expect(c.offer!.isUpdate, isTrue);
      final notice = c.notices.first;
      c.acceptOffer('ann', 'new');
      expect(await notice, 'Password updated.');
      expect(manager.vault.byId(a.id)!.password, 'new');
      expect(manager.vault.loginCount, 1);
    });

    test('Never for this site stops all future offers there', () {
      signIn();
      c.neverForSite();
      expect(manager.vault.isNeverSaved('https://example.com'), isTrue);
      expect(c.offer, isNull);
      signIn(pw: 'again');
      expect(c.offer, isNull);
    });

    test('Not now drops the offer without saving', () {
      signIn();
      c.dismissOffer();
      expect(c.offer, isNull);
      expect(manager.vault.loginCount, 0);
    });

    test('the offer waits for its own tab', () {
      signIn();
      c.activeTabChanged('t2');
      expect(c.visibleOffer, isNull);
      c.activeTabChanged('t1');
      expect(c.visibleOffer, isNotNull);
    });

    test('closing the tab drops the offer', () {
      signIn();
      c.tabClosed('t1');
      expect(c.offer, isNull);
    });

    test('an ignored offer expires and the password is forgotten', () async {
      final quick = PasswordShellController(
        manager,
        offerTtl: const Duration(milliseconds: 30),
      );
      quick.activeTabChanged('t1');
      quick.handleMessage(
        tab.ctx,
        tab.msg('submit', {
          'flow': 'login',
          'username': 'a',
          'password': 'p',
          'oldPassword': '',
        }),
      );
      quick.handleMessage(tab.ctx, tab.msg('forms', {'pw': 0}, null, 'doc2'));
      expect(quick.offer, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(quick.offer, isNull);
      quick.dispose();
    });

    test('a failed sign-in (form still there) offers nothing', () {
      c.handleMessage(
        tab.ctx,
        tab.msg('submit', {
          'flow': 'login',
          'username': 'a',
          'password': 'wrong',
          'oldPassword': '',
        }),
      );
      c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 1}, null, 'doc2'));
      expect(c.offer, isNull);
    });
  });

  test('the page-has-login-form flag follows the page reports', () {
    c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 2}));
    expect(c.pageHasLoginForm('t1'), isTrue);
    c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 0}));
    expect(c.pageHasLoginForm('t1'), isFalse);
    c.handleMessage(tab.ctx, tab.msg('forms', {'pw': 1}));
    c.pageNavigated('t1');
    expect(c.pageHasLoginForm('t1'), isFalse);
  });
}
