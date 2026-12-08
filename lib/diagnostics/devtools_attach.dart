import 'package:saboor_browser/rendering/cdp_connection.dart';

/// What the docked DevTools panel should do for a tab.
sealed class DevToolsAttach {
  const DevToolsAttach();
}

/// Load [frontendUrl] in the panel.
class DevToolsReady extends DevToolsAttach {
  const DevToolsReady(this.frontendUrl);
  final String frontendUrl;
}

/// Nothing to inspect yet (the start page): not an error, and the panel
/// connects by itself once a page is loaded.
class DevToolsNeedsPage extends DevToolsAttach {
  const DevToolsNeedsPage(this.message);
  final String message;
}

/// Something actually went wrong.
class DevToolsFailed extends DevToolsAttach {
  const DevToolsFailed(this.message);
  final String message;
}

const String kDevToolsNeedsPageMessage =
    'DevTools inspects web pages. Open a page in this tab and it will '
    'connect automatically.';

/// Said when DevTools is asked for but Cinder was started without the opt-in.
const String kDevToolsOffMessage =
    'DevTools is off. Start Cinder with --cinder-devtools to turn it on; '
    'that opens a debugging port on this PC.';

/// Shown on screen for as long as the debugging port is open.
const String kDevToolsPortNotice =
    'Developer mode: a DevTools debugging port is open on this PC, so any '
    'program on it can control this browser. Restart Cinder without '
    '--cinder-devtools to close it.';

final RegExp _safeTargetId = RegExp(r'^[A-Za-z0-9\-_]+$');

/// Works out how to attach DevTools to one tab.
///
/// The tab's own in-process connection is a connection to that page alone, so
/// the page is simply asked which engine target it is (`Target.getTargetInfo`
/// without an id): no URL matching (the address Cinder shows and the one the
/// engine reports differ on trailing slashes, redirects and fragments, and
/// several tabs can show the same address) and no script run in the page.
///
/// Only the opt-in docked panel uses the result: it needs the engine's
/// loopback DevTools port, which the app otherwise does not open.
Future<DevToolsAttach> resolveDevToolsAttach({
  required Future<CdpTransport?> Function() transport,
  required int port,
  required String tabUrl,
}) async {
  if (port <= 0) {
    return const DevToolsFailed('DevTools is not available in this window.');
  }
  if (tabUrl.isEmpty || tabUrl == 'about:blank') {
    return const DevToolsNeedsPage(kDevToolsNeedsPageMessage);
  }
  String? target;
  try {
    final t = await transport();
    if (t == null) {
      return const DevToolsFailed('Could not reach the browser engine.');
    }
    final info = (await t.send('Target.getTargetInfo'))['targetInfo'];
    final id = info is Map ? info['targetId'] : null;
    target = id is String && id.isNotEmpty ? id : null;
  } catch (e) {
    return DevToolsFailed('Could not reach the browser engine: $e');
  }
  if (target == null) {
    return const DevToolsFailed(
      'Could not find this page in the browser engine. Try reloading it.',
    );
  }
  // The id is spliced into a URL: only ever use what the engine's own id
  // alphabet allows.
  if (!_safeTargetId.hasMatch(target)) {
    return const DevToolsFailed('The browser engine returned an unusable id.');
  }
  return DevToolsReady(
    'http://127.0.0.1:$port/devtools/inspector.html'
    '?ws=127.0.0.1:$port/devtools/page/$target',
  );
}
