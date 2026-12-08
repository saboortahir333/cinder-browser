import 'package:flutter/foundation.dart';

/// The preference (encrypted cloud record, never on disk) that switches
/// "clear website logins when Cinder closes" on.
const String kClearEngineDataPref = 'security.clearEngineDataOnExit';

/// Whether the browser engine's own folder (website cookies, cache, site
/// storage) is deleted when Cinder closes. Off by default: websites stay
/// logged in between launches.
///
/// The choice comes from the cloud preferences, so it is known after unlock.
/// It is kept for the rest of the run, including after a sign-out, so that
/// signing out never leaves website logins behind that the user asked to clear.
/// Guests have no preference and keep the default.
class EngineDataPolicy extends ChangeNotifier {
  EngineDataPolicy();

  static final EngineDataPolicy instance = EngineDataPolicy();

  bool _clear = false;

  bool get clearOnExit => _clear;

  void set(bool value) {
    if (value == _clear) return;
    _clear = value;
    notifyListeners();
  }
}
