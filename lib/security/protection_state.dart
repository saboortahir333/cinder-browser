/// What the site panel may truthfully say about tracker blocking on a page.
///
/// "Protected" is only claimed when every part of the chain is in place: the
/// global switch is on, the site is not excepted, and the request filter that
/// actually blocks is connected to the engine.
enum ProtectionState {
  /// Blocking is on and the filter is attached to the engine.
  active,

  /// The user turned protections off for this site.
  siteOff,

  /// Tracker blocking is off for every site (Privacy and security).
  globalOff,

  /// Blocking is switched on but the filter is not attached (it failed to
  /// start or lost its connection): pages currently load unfiltered.
  unavailable,
}

ProtectionState protectionState({
  required bool trackersEnabled,
  required bool siteEnabled,
  required bool filterConnected,
}) {
  if (!trackersEnabled) return ProtectionState.globalOff;
  if (!siteEnabled) return ProtectionState.siteOff;
  if (!filterConnected) return ProtectionState.unavailable;
  return ProtectionState.active;
}

/// Delay before the next attempt to re-attach a lost request filter:
/// 2 s, 4 s, 8 s ... capped at 30 s.
Duration filterRetryDelay(int attempt) {
  final seconds = 2 << (attempt < 0 ? 0 : (attempt > 4 ? 4 : attempt));
  return Duration(seconds: seconds > 30 ? 30 : seconds);
}
