import 'package:saboor_browser/rendering/compat_service.dart';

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

final RegExp _safeTargetId = RegExp(r'^[A-Za-z0-9\-_]+$');

/// Works out how to attach DevTools to one tab.
///
/// The tab is located in the engine with the same marker lookup the
/// compatibility renderer uses, not by comparing URLs: the address Cinder
/// shows and the one the engine reports differ on trailing slashes, redirects
/// and fragments, and several tabs can show the same address.
Future<DevToolsAttach> resolveDevToolsAttach({
  required CompatRenderService engine,
  required int port,
  required String tabId,
  required String tabUrl,
  required Future<void> Function(String marker) mark,
}) async {
  if (port <= 0) {
    return const DevToolsFailed('DevTools is not available in this window.');
  }
  if (tabUrl.isEmpty || tabUrl == 'about:blank') {
    return const DevToolsNeedsPage(kDevToolsNeedsPageMessage);
  }
  final String? target;
  try {
    target = await engine.targetFor(tabId: tabId, url: tabUrl, mark: mark);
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
