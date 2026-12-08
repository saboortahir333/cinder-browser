/// Decides whether the installed Microsoft Edge WebView2 Runtime is new enough
/// for the browser's web traffic to use quantum-resistant key exchange.
///
/// Web pages are loaded by WebView2, which is Chromium. Chromium (Chrome and
/// Edge) turned on the hybrid X25519MLKEM768 key exchange for TLS by default in
/// version 131, so a connection to a server that also supports it cannot be
/// recorded now and decrypted later by a quantum computer. WebView2 shares
/// Edge's engine; this treats it as following the same version, which is the
/// intended design but not something this file can check on a live connection.
///
/// A runtime older than that also lacks every security fix since, so the same
/// notice is worth showing for that reason alone.
library;

/// First Chromium major version that offers X25519MLKEM768 by default.
const int kMinPostQuantumTlsMajor = 131;

/// Where the notice sends people to update. A stable landing page, not a
/// deep link that could move.
const String kWebView2UpdateUrl =
    'https://developer.microsoft.com/microsoft-edge/webview2/';

enum RuntimeStatus {
  /// New enough.
  current,

  /// Older than [kMinPostQuantumTlsMajor].
  outdated,

  /// Not installed, or a version string that cannot be read. Nothing is
  /// claimed either way, and no notice is shown (a missing runtime already
  /// has its own message).
  unknown,
}

class RuntimeAssessment {
  const RuntimeAssessment._(this.status, this.major, this.version);

  final RuntimeStatus status;

  /// The Chromium major version, when it could be read.
  final int? major;

  /// The version text as reported, trimmed.
  final String? version;

  /// What to tell the user, or `null` when there is nothing to say.
  String? get notice => status == RuntimeStatus.outdated
      ? 'Your Microsoft Edge WebView2 Runtime (version $version) is out of '
            'date. Update it for the latest security fixes and '
            'quantum-resistant encryption.'
      : null;
}

/// Reads the version string `WebviewController.getWebViewVersion()` returns
/// (for example `131.0.2903.51`, possibly followed by a channel name such as
/// `canary` on preview builds) and says whether it is new enough.
///
/// Never throws. Anything that is not clearly a version gives
/// [RuntimeStatus.unknown] rather than a wrong claim.
RuntimeAssessment assessWebViewRuntime(String? reported) {
  final text = reported?.trim();
  if (text == null || text.isEmpty) {
    return const RuntimeAssessment._(RuntimeStatus.unknown, null, null);
  }
  // A major of 1-4 digits followed by a dot, whitespace or the end.
  final match = RegExp(r'^(\d{1,4})(?=[.\s]|$)').firstMatch(text);
  final major = match == null ? null : int.tryParse(match.group(1)!);
  if (major == null || major < 1) {
    return const RuntimeAssessment._(RuntimeStatus.unknown, null, null);
  }
  return RuntimeAssessment._(
    major >= kMinPostQuantumTlsMajor
        ? RuntimeStatus.current
        : RuntimeStatus.outdated,
    major,
    text,
  );
}
