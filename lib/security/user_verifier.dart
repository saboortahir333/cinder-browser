import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VerifyResult {
  /// The user proved who they are (Windows Hello, PIN, fingerprint, ...).
  verified,

  /// The user closed the prompt or failed the check.
  denied,

  /// The device has no Windows Hello / PIN set up, so there is nothing to ask.
  notConfigured,

  /// An earlier prompt is still open; the person must finish or close it.
  busy,

  /// The check could not run (not Windows, the native side is missing, ...).
  unavailable,
}

/// Asks the person at the keyboard to prove who they are before something
/// sensitive happens (showing, copying or exporting saved passwords).
///
/// The Windows implementation shows the system's own Windows Hello prompt
/// (`UserConsentVerifier`), so Cinder never sees a PIN, fingerprint or Windows
/// password. When the PC has no Hello/PIN set up there is nothing to verify
/// and the action is allowed, as in Chrome and Edge.
abstract class UserVerifier {
  factory UserVerifier() => Platform.isWindows
      ? const WindowsUserVerifier()
      : const NoUserVerifier();

  Future<VerifyResult> verify(String reason);
}

/// Whether [result] lets the action go ahead.
bool allowsAction(VerifyResult result) =>
    result == VerifyResult.verified ||
    result == VerifyResult.notConfigured ||
    result == VerifyResult.unavailable;

/// What to tell the person when [result] did not let the action go ahead.
String verifyRefusalMessage(VerifyResult result) => result == VerifyResult.busy
    ? 'A Windows security prompt is already open. Finish or close it first.'
    : 'Windows could not confirm it is you.';

/// Used where no OS prompt exists (and in tests): never blocks.
class NoUserVerifier implements UserVerifier {
  const NoUserVerifier();

  @override
  Future<VerifyResult> verify(String reason) async => VerifyResult.unavailable;
}

class WindowsUserVerifier implements UserVerifier {
  const WindowsUserVerifier();

  static const MethodChannel _channel = MethodChannel('cinder/auth');

  @override
  Future<VerifyResult> verify(String reason) async {
    try {
      final result = await _channel.invokeMethod<String>('verify', {
        'reason': reason.length > 200 ? reason.substring(0, 200) : reason,
      });
      return switch (result) {
        'verified' => VerifyResult.verified,
        'notConfigured' => VerifyResult.notConfigured,
        'busy' => VerifyResult.busy,
        'unavailable' => VerifyResult.unavailable,
        _ => VerifyResult.denied,
      };
    } on MissingPluginException {
      return VerifyResult.unavailable;
    } catch (error) {
      debugPrint('UserVerifier failed: ${error.runtimeType}');
      return VerifyResult.denied;
    }
  }
}
