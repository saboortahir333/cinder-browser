import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_vault.dart';

/// "Save this password?" / "Update this password?" shown to the user.
///
/// The offer holds the secret until the user decides; it is dropped, never
/// stored, if they ignore it. It never prints the password.
class SaveOffer {
  const SaveOffer({
    required this.origin,
    required this.username,
    required this.password,
    this.existingId,
    this.generated = false,
  });

  final String origin;
  final String username;
  final String password;

  /// Set when this would change an already saved login.
  final String? existingId;
  final bool generated;

  bool get isUpdate => existingId != null;

  @override
  String toString() =>
      'SaveOffer($origin, ${isUpdate ? 'update' : 'save'}, password: <redacted>)';
}

class _Pending {
  _Pending({
    required this.origin,
    required this.doc,
    required this.flow,
    required this.username,
    required this.password,
    required this.oldPassword,
    required this.at,
    required this.generated,
  });

  final String origin;
  final String doc;
  final FormFlow flow;
  final String username;
  final String password;
  final String oldPassword;
  final DateTime at;
  final bool generated;
}

/// Decides, per tab, when a form the user submitted was a *successful* login
/// worth offering to save.
///
/// A login is assumed to have worked when, after the submit, the page no
/// longer shows a password field: either the same document removed it (a
/// single-page app) or a new document loaded without one. A login form that is
/// still there means the sign-in failed, so nothing is offered (this is the
/// rule Chrome and Firefox use too). Because a slow server may take seconds to
/// answer, reports from the *same* document only count once the script says
/// they are final.
///
/// A user-name-only first step (Google, Microsoft) is remembered for a few
/// minutes and joined to the password typed on the next page.
class LoginFlowTracker {
  LoginFlowTracker({
    this.pendingTtl = const Duration(seconds: 45),
    this.usernameTtl = const Duration(minutes: 3),
    this.generatedTtl = const Duration(minutes: 30),
  });

  final Duration pendingTtl;
  final Duration usernameTtl;
  final Duration generatedTtl;

  _Pending? _pending;
  String? _stepOrigin;
  String? _stepUsername;
  DateTime? _stepAt;
  String? _generatedOrigin;
  String? _generatedPassword;
  DateTime? _generatedAt;

  bool get hasPending => _pending != null;

  /// The browser filled a password it generated (so the save offer can say so).
  void noteGenerated(String origin, String password, DateTime now) {
    _generatedOrigin = origin;
    _generatedPassword = password;
    _generatedAt = now;
  }

  void reset() {
    _pending = null;
    _stepOrigin = _stepUsername = null;
    _stepAt = null;
    _generatedOrigin = _generatedPassword = null;
    _generatedAt = null;
  }

  /// The user submitted a form.
  void onSubmit(SubmitMessage m, DateTime now) {
    if (m.flow == FormFlow.username) {
      _stepOrigin = m.origin;
      _stepUsername = m.username;
      _stepAt = now;
      _pending = null;
      return;
    }
    var username = m.username;
    if (username.isEmpty &&
        _stepUsername != null &&
        _stepOrigin == m.origin &&
        _stepAt != null &&
        now.difference(_stepAt!) <= usernameTtl) {
      username = _stepUsername!;
    }
    final generated =
        _generatedPassword != null &&
        _generatedPassword == m.password &&
        _generatedOrigin == m.origin &&
        _generatedAt != null &&
        now.difference(_generatedAt!) <= generatedTtl;
    _pending = _Pending(
      origin: m.origin,
      doc: m.doc,
      flow: m.flow,
      username: username,
      password: m.password,
      oldPassword: m.oldPassword,
      at: now,
      generated: generated,
    );
  }

  /// The page reported its password fields. Returns an offer when the earlier
  /// submit now looks like a success and there is something to save.
  SaveOffer? onForms(FormsMessage m, DateTime now, PasswordVault vault) {
    final pending = _pending;
    if (pending == null) return null;
    if (now.difference(pending.at) > pendingTtl) {
      _pending = null;
      return null;
    }
    final sameDocument = m.doc == pending.doc;
    if (m.passwordFields > 0) {
      // Still a login form: the sign-in failed. For the document that
      // submitted, wait for the final report (the server may be slow).
      if (!sameDocument || m.last) _pending = null;
      return null;
    }
    // No password field any more: the login most likely worked.
    _pending = null;
    return _offerFor(pending, vault);
  }

  SaveOffer? _offerFor(_Pending p, PasswordVault vault) {
    if (!vault.offerToSave) return null;
    if (vault.isNeverSaved(p.origin)) return null;
    var username = p.username;
    if (p.flow == FormFlow.change && username.isEmpty) {
      // "Change password" often has no user name field: it is the saved
      // login whose password was just replaced.
      final here = [
        for (final e in vault.logins)
          if (PasswordOrigin.sameSite(e.origin, p.origin)) e,
      ];
      final byOld = here.where((e) => e.password == p.oldPassword).toList();
      if (byOld.length == 1) {
        username = byOld.single.username;
      } else if (here.length == 1) {
        username = here.single.username;
      }
    }
    final existing = vault.findLogin(p.origin, username);
    if (existing != null) {
      if (existing.password == p.password) {
        vault.markUsed(existing.id);
        return null; // nothing new to save
      }
      return SaveOffer(
        origin: p.origin,
        username: existing.username,
        password: p.password,
        existingId: existing.id,
        generated: p.generated,
      );
    }
    return SaveOffer(
      origin: p.origin,
      username: username,
      password: p.password,
      generated: p.generated,
    );
  }
}
