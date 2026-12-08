import 'package:flutter/foundation.dart';

/// The preference (kept in the encrypted cloud record, never on disk) that
/// switches "ask every launch" on.
const String kAskEveryLaunchPref = 'security.askEveryLaunch';

/// Decides whether the two small OS-protected secrets that keep a user signed
/// in may be written to this PC:
///
///  * the sign-in session (refresh token), and
///  * the cached vault key (so the sync passphrase is not asked each launch).
///
/// Default: allowed. With "ask every launch" on, neither is ever written; the
/// browser asks for the account password and the sync passphrase on every
/// start, and everything stays in memory.
///
/// The choice itself lives in the cloud preferences, so it is known only after
/// the account is unlocked. Until then the default applies, and [setAskEveryLaunch]
/// then deletes whatever was written in that short window.
class StaySignedIn extends ChangeNotifier {
  StaySignedIn();

  static final StaySignedIn instance = StaySignedIn();

  bool _ask = false;
  final List<({Future<void> Function() wipe, Future<void> Function() rewrite})>
  _hooks = [];

  /// True when nothing may be kept on this PC to stay signed in.
  bool get askEveryLaunch => _ask;

  /// True when the stores may write their secret to disk.
  bool get mayPersist => !_ask;

  /// A store registers how to delete its secret ([wipe]) and how to write the
  /// current one again ([rewrite]) when the setting changes.
  void addHooks({
    required Future<void> Function() wipe,
    required Future<void> Function() rewrite,
  }) {
    _hooks.add((wipe: wipe, rewrite: rewrite));
  }

  /// Applies the setting. Turning it on deletes what is stored; turning it off
  /// writes the current session and key so the next launch stays signed in.
  /// Returns false if any store could not be updated.
  Future<bool> setAskEveryLaunch(bool value) async {
    if (value == _ask) return true;
    _ask = value;
    notifyListeners();
    var ok = true;
    for (final hook in List.of(_hooks)) {
      try {
        await (value ? hook.wipe() : hook.rewrite());
      } catch (_) {
        ok = false;
      }
    }
    return ok;
  }

  /// Back to the default after a sign-out (the next account decides again).
  void reset() {
    if (!_ask) return;
    _ask = false;
    notifyListeners();
  }
}
