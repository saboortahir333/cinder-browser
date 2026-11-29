import 'dart:convert';
import 'dart:math';

import 'package:saboor_browser/passwords/login_form_script.dart';
import 'package:saboor_browser/passwords/password_origin.dart';

/// Which kind of field the user put the cursor in.
enum FieldKind { user, pass, newPass }

/// What the form the user is looking at is for.
enum FormFlow { login, signup, change, username }

enum SuggestionKey { down, up, enter }

/// A field rectangle in page (CSS) pixels, relative to the page viewport.
class FieldRect {
  const FieldRect(this.x, this.y, this.w, this.h);
  final double x, y, w, h;
}

/// A message from the login script in the page. Everything in it is
/// attacker-controlled data until [PasswordPageBridge.parse] has accepted it.
sealed class PageLoginMessage {
  const PageLoginMessage(this.origin, this.doc);

  /// Origin of the page that sent it (checked against the tab's address).
  final String origin;

  /// Identifies one document, so "the same page is still showing the form"
  /// can be told apart from "a new page loaded".
  final String doc;
}

class FieldFocusMessage extends PageLoginMessage {
  const FieldFocusMessage(
    super.origin,
    super.doc, {
    required this.kind,
    required this.flow,
    required this.rect,
  });

  final FieldKind kind;
  final FormFlow flow;
  final FieldRect rect;
}

class DismissMessage extends PageLoginMessage {
  const DismissMessage(super.origin, super.doc);
}

class KeyMessage extends PageLoginMessage {
  const KeyMessage(super.origin, super.doc, this.key);
  final SuggestionKey key;
}

/// The user submitted a form. Carries the typed credentials, so it never
/// prints them.
class SubmitMessage extends PageLoginMessage {
  const SubmitMessage(
    super.origin,
    super.doc, {
    required this.flow,
    required this.username,
    required this.password,
    required this.oldPassword,
  });

  final FormFlow flow;
  final String username;
  final String password;

  /// The current password on a "change password" form.
  final String oldPassword;

  @override
  String toString() =>
      'SubmitMessage($flow, $origin, user: <redacted>, password: <redacted>)';
}

/// How many visible password fields the page shows right now.
class FormsMessage extends PageLoginMessage {
  const FormsMessage(
    super.origin,
    super.doc, {
    required this.passwordFields,
    required this.last,
  });

  final int passwordFields;

  /// The final report after a submit: the form is still there for good.
  final bool last;
}

/// The browser's end of the login script of ONE tab.
///
/// Every tab gets its own secret [token] and [hook] name. The token proves a
/// message came from our script (a page or an iframe cannot read it); the
/// hook is the one function the browser calls to tell the script whether
/// suggestions are showing. Messages are accepted only when the token matches
/// AND the origin they claim is the origin of the tab's current address.
class PasswordPageBridge {
  PasswordPageBridge({Random? random})
    : token = _randomString(random ?? Random.secure(), 24),
      hook = '__cpm_${_randomString(random ?? Random.secure(), 10)}';

  static const int maxRawLength = 24 * 1024;
  static const int maxText = 6000;

  final String token;
  final String hook;

  static String _randomString(Random rng, int length) {
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final out = StringBuffer();
    for (var i = 0; i < length; i++) {
      out.write(alphabet[rng.nextInt(alphabet.length)]);
    }
    return out.toString();
  }

  /// Registered with `addScriptToExecuteOnDocumentCreated`.
  String get contentScript =>
      LoginFormScript.content(token: token, hook: hook);

  String fillScript({
    required String pageUrl,
    required String username,
    required String password,
    bool newPassword = false,
  }) {
    final origin = PasswordOrigin.of(pageUrl) ?? '';
    return LoginFormScript.fill(
      origin: origin,
      username: username,
      password: password,
      newPassword: newPassword,
    );
  }

  String stateScript({required bool armed, required bool navigating}) =>
      LoginFormScript.state(hook: hook, armed: armed, navigating: navigating);

  /// Returns the message, or `null` for anything that is not exactly what the
  /// script sends from the page the tab is showing.
  PageLoginMessage? parse(dynamic raw, {required String senderUrl}) {
    final senderOrigin = PasswordOrigin.of(senderUrl);
    if (senderOrigin == null) return null;
    dynamic message = raw;
    if (message is String) {
      if (message.length > maxRawLength) return null;
      try {
        message = jsonDecode(message);
      } catch (_) {
        return null;
      }
    }
    if (message is! Map) return null;
    if (message['cpm'] != 1) return null;
    final t = message['t'];
    if (t is! String || !_constantTimeEquals(t, token)) return null;
    final origin = message['o'];
    if (origin is! String || origin != senderOrigin) return null;
    final doc = message['d'];
    if (doc is! String || doc.isEmpty || doc.length > 32) return null;
    final type = message['m'];
    switch (type) {
      case 'focus':
        final kind = switch (message['kind']) {
          'user' => FieldKind.user,
          'pass' => FieldKind.pass,
          'newpass' => FieldKind.newPass,
          _ => null,
        };
        final flow = switch (message['flow']) {
          'login' => FormFlow.login,
          'signup' => FormFlow.signup,
          'change' => FormFlow.change,
          _ => null,
        };
        final rect = _rect(message['rect']);
        if (kind == null || flow == null || rect == null) return null;
        return FieldFocusMessage(
          origin,
          doc,
          kind: kind,
          flow: flow,
          rect: rect,
        );
      case 'dismiss':
        return DismissMessage(origin, doc);
      case 'key':
        final key = switch (message['k']) {
          'down' => SuggestionKey.down,
          'up' => SuggestionKey.up,
          'enter' => SuggestionKey.enter,
          _ => null,
        };
        if (key == null) return null;
        return KeyMessage(origin, doc, key);
      case 'submit':
        final flow = switch (message['flow']) {
          'login' => FormFlow.login,
          'signup' => FormFlow.signup,
          'change' => FormFlow.change,
          'username' => FormFlow.username,
          _ => null,
        };
        final username = _text(message['username']);
        final password = _text(message['password']);
        final old = _text(message['oldPassword']);
        if (flow == null || username == null || password == null || old == null) {
          return null;
        }
        if (flow == FormFlow.username
            ? username.isEmpty
            : password.isEmpty) {
          return null;
        }
        return SubmitMessage(
          origin,
          doc,
          flow: flow,
          username: username,
          password: password,
          oldPassword: old,
        );
      case 'forms':
        final pw = message['pw'];
        if (pw is! int || pw < 0 || pw > 1000) return null;
        return FormsMessage(
          origin,
          doc,
          passwordFields: pw,
          last: message['last'] == true,
        );
    }
    return null;
  }

  static String? _text(Object? v) {
    if (v == null) return '';
    if (v is! String || v.length > maxText) return null;
    return v;
  }

  static FieldRect? _rect(Object? v) {
    if (v is! Map) return null;
    double? num_(Object? n) {
      if (n is! num || !n.isFinite) return null;
      final d = n.toDouble();
      return d.abs() > 1e6 ? null : d;
    }

    final x = num_(v['x']), y = num_(v['y']), w = num_(v['w']), h = num_(v['h']);
    if (x == null || y == null || w == null || h == null) return null;
    if (w < 0 || h < 0) return null;
    return FieldRect(x, y, w, h);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
