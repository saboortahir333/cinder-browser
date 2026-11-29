import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';

Map<String, dynamic> _msg(PasswordPageBridge b, String type, [Map<String, dynamic> extra = const {}]) => {
  'cpm': 1,
  't': b.token,
  'o': 'https://example.com',
  'd': 'doc1',
  'm': type,
  ...extra,
};

void main() {
  const url = 'https://example.com/login';
  late PasswordPageBridge bridge;

  setUp(() => bridge = PasswordPageBridge());

  group('tokens', () {
    test('every bridge has its own unguessable token and hook name', () {
      final seen = <String>{};
      final hooks = <String>{};
      for (var i = 0; i < 100; i++) {
        final b = PasswordPageBridge();
        expect(b.token.length, 24);
        expect(b.hook.startsWith('__cpm_'), isTrue);
        seen.add(b.token);
        hooks.add(b.hook);
      }
      expect(seen.length, 100);
      expect(hooks.length, 100);
    });

    test('the content script embeds the token and hook exactly once', () {
      final js = bridge.contentScript;
      expect(RegExp(RegExp.escape(jsonEncode(bridge.token))).allMatches(js).length, 1);
      expect(RegExp(RegExp.escape(jsonEncode(bridge.hook))).allMatches(js).length, 1);
      expect(js.contains('__TOKEN__'), isFalse);
      expect(js.contains('__DETECT__'), isFalse);
    });

    test('the content script only runs in the top frame on web pages', () {
      final js = bridge.contentScript;
      expect(js, contains('window !== window.top'));
      expect(js, contains('https?:'));
      expect(js, contains('isTrusted'));
    });
  });

  group('parse', () {
    test('accepts each message type from the right page', () {
      final focus = bridge.parse(
        _msg(bridge, 'focus', {'kind': 'user', 'flow': 'login', 'rect': {'x': 10, 'y': 20.5, 'w': 300, 'h': 24}}),
        senderUrl: url,
      ) as FieldFocusMessage;
      expect(focus.kind, FieldKind.user);
      expect(focus.flow, FormFlow.login);
      expect(focus.rect.y, 20.5);
      expect(focus.origin, 'https://example.com');

      expect(bridge.parse(_msg(bridge, 'dismiss'), senderUrl: url), isA<DismissMessage>());
      expect((bridge.parse(_msg(bridge, 'key', {'k': 'down'}), senderUrl: url) as KeyMessage).key,
          SuggestionKey.down);
      final submit = bridge.parse(
        _msg(bridge, 'submit', {'flow': 'login', 'username': 'ann', 'password': 'pw', 'oldPassword': ''}),
        senderUrl: url,
      ) as SubmitMessage;
      expect((submit.username, submit.password), ('ann', 'pw'));
      final forms = bridge.parse(_msg(bridge, 'forms', {'pw': 2, 'last': true}), senderUrl: url) as FormsMessage;
      expect((forms.passwordFields, forms.last), (2, true));
    });

    test('accepts a JSON string as well as a decoded map', () {
      expect(bridge.parse(jsonEncode(_msg(bridge, 'dismiss')), senderUrl: url), isA<DismissMessage>());
    });

    test('rejects a wrong or missing token (a page or iframe cannot forge messages)', () {
      for (final token in ['', 'guess', bridge.token.substring(1), '${bridge.token}x']) {
        final m = _msg(bridge, 'submit', {'flow': 'login', 'username': 'a', 'password': 'p', 'oldPassword': ''})
          ..['t'] = token;
        expect(bridge.parse(m, senderUrl: url), isNull, reason: token);
      }
      final noToken = _msg(bridge, 'dismiss')..remove('t');
      expect(bridge.parse(noToken, senderUrl: url), isNull);
      // Another tab's token is no good either.
      final other = PasswordPageBridge();
      expect(bridge.parse(_msg(other, 'dismiss'), senderUrl: url), isNull);
    });

    test('rejects a message that claims a different origin than the tab', () {
      expect(bridge.parse(_msg(bridge, 'dismiss'), senderUrl: 'https://evil.com/'), isNull);
      expect(bridge.parse(_msg(bridge, 'dismiss'), senderUrl: 'http://example.com/'), isNull);
      expect(bridge.parse(_msg(bridge, 'dismiss'), senderUrl: 'https://example.com:8443/'), isNull);
      final lie = _msg(bridge, 'dismiss')..['o'] = 'https://bank.com';
      expect(bridge.parse(lie, senderUrl: 'https://example.com/'), isNull);
    });

    test('rejects senders that are not ordinary web pages', () {
      for (final u in ['about:blank', 'file:///x.html', 'https://x.cinder.local/', '']) {
        expect(bridge.parse(_msg(bridge, 'dismiss'), senderUrl: u), isNull, reason: u);
      }
    });

    test('rejects malformed shapes', () {
      Object? p(Map<String, dynamic> m) => bridge.parse(m, senderUrl: url);
      expect(bridge.parse('not json', senderUrl: url), isNull);
      expect(bridge.parse(42, senderUrl: url), isNull);
      expect(bridge.parse(null, senderUrl: url), isNull);
      expect(bridge.parse('x' * 30000, senderUrl: url), isNull);
      expect(p({..._msg(bridge, 'dismiss'), 'cpm': 2}), isNull);
      expect(p(_msg(bridge, 'whatever')), isNull);
      expect(p({..._msg(bridge, 'dismiss'), 'd': ''}), isNull);
      expect(p({..._msg(bridge, 'dismiss'), 'd': 5}), isNull);
      expect(p(_msg(bridge, 'focus', {'kind': 'admin', 'flow': 'login', 'rect': {'x': 1, 'y': 1, 'w': 1, 'h': 1}})), isNull);
      expect(p(_msg(bridge, 'focus', {'kind': 'user', 'flow': 'login', 'rect': {'x': double.nan, 'y': 1, 'w': 1, 'h': 1}})), isNull);
      expect(p(_msg(bridge, 'focus', {'kind': 'user', 'flow': 'login', 'rect': {'x': 1e12, 'y': 1, 'w': 1, 'h': 1}})), isNull);
      expect(p(_msg(bridge, 'focus', {'kind': 'user', 'flow': 'login', 'rect': {'x': 1, 'y': 1, 'w': -5, 'h': 1}})), isNull);
      expect(p(_msg(bridge, 'focus', {'kind': 'user', 'flow': 'login', 'rect': 'x'})), isNull);
      expect(p(_msg(bridge, 'key', {'k': 'delete'})), isNull);
      expect(p(_msg(bridge, 'forms', {'pw': -1})), isNull);
      expect(p(_msg(bridge, 'forms', {'pw': 'many'})), isNull);
      expect(p(_msg(bridge, 'forms', {'pw': 100000})), isNull);
      // A login submit needs a password; a username step needs a user name.
      expect(p(_msg(bridge, 'submit', {'flow': 'login', 'username': 'a', 'password': '', 'oldPassword': ''})), isNull);
      expect(p(_msg(bridge, 'submit', {'flow': 'username', 'username': '', 'password': '', 'oldPassword': ''})), isNull);
      expect(p(_msg(bridge, 'submit', {'flow': 'login', 'username': 5, 'password': 'p', 'oldPassword': ''})), isNull);
      expect(p(_msg(bridge, 'submit', {'flow': 'login', 'username': 'a', 'password': 'x' * 7000, 'oldPassword': ''})), isNull);
      expect(p(_msg(bridge, 'submit', {'flow': 'root', 'username': 'a', 'password': 'p', 'oldPassword': ''})), isNull);
    });

    test('a username-first step carries no password', () {
      final m = bridge.parse(
        _msg(bridge, 'submit', {'flow': 'username', 'username': 'ann@x.org', 'password': '', 'oldPassword': ''}),
        senderUrl: url,
      ) as SubmitMessage;
      expect(m.flow, FormFlow.username);
    });

    test('a submit message never prints its secrets', () {
      final m = bridge.parse(
        _msg(bridge, 'submit', {'flow': 'login', 'username': 'ann@secret.org', 'password': 'hunter2-XYZ', 'oldPassword': ''}),
        senderUrl: url,
      )!;
      expect(m.toString().contains('hunter2'), isFalse);
      expect(m.toString().contains('ann@secret'), isFalse);
    });
  });

  group('fill script', () {
    test('is bound to the page origin the user is looking at', () {
      final js = bridge.fillScript(pageUrl: 'https://www.example.com/a?b=1', username: 'u', password: 'p');
      expect(js, contains('"https://www.example.com"'));
      expect(js, contains('location.origin !== ORIGIN'));
    });

    test('quotes, backslashes, line breaks and script tags stay inside the string literal', () {
      const nasty = 'a"b\\c\nd e</script>f\'g';
      final js = bridge.fillScript(pageUrl: 'https://example.com', username: 'u', password: nasty);
      expect(js, contains(jsonEncode(nasty)));
      // The literal is valid JSON, so a JS engine reads it back exactly.
      final literal = RegExp(r'PASS = ("(?:[^"\\]|\\.)*")').firstMatch(js)!.group(1)!;
      expect(jsonDecode(literal), nasty);
    });

    test('a password that looks like a placeholder is never expanded', () {
      final js = bridge.fillScript(pageUrl: 'https://example.com', username: '__PASS__', password: '__DETECT__');
      expect(RegExp(r'function lc\(').allMatches(js).length, 1);
      expect(js, contains('PASS = "__DETECT__"'));
      expect(js, contains('USER = "__PASS__"'));
    });

    test('new-password mode is selected explicitly', () {
      expect(bridge.fillScript(pageUrl: 'https://example.com', username: '', password: 'p', newPassword: true),
          contains('MODE = "new"'));
      expect(bridge.fillScript(pageUrl: 'https://example.com', username: 'u', password: 'p'),
          contains('MODE = "login"'));
    });

    test('a page that is not a web page gets a script that does nothing', () {
      final js = bridge.fillScript(pageUrl: 'about:blank', username: 'u', password: 'p');
      expect(js, contains('ORIGIN = ""'));
    });

    test('the state script calls only the per-tab hook', () {
      final js = bridge.stateScript(armed: true, navigating: false);
      expect(js, contains(jsonEncode(bridge.hook)));
      expect(js, contains('f(true,false)'));
    });
  });
}
