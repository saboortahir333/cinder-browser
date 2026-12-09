import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// One browser tab: a platform WebView plus the state the UI needs.
///
/// Every main-frame navigation is checked by [UrlPolicy] (the same default-deny
/// rules as desktop), so page-supplied links cannot reach `javascript:`,
/// `data:`, `file:` and similar schemes.
class BrowserTab extends ChangeNotifier {
  BrowserTab({
    required this.id,
    required this.onNotice,
    Uri? initialUri,
  }) {
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigationRequest,
          onPageStarted: (url) {
            this.url = url;
            isLoading = true;
            progress = 0;
            error = null;
            notifyListeners();
          },
          onProgress: (percent) {
            progress = percent / 100;
            notifyListeners();
          },
          onPageFinished: (url) async {
            this.url = url;
            isLoading = false;
            progress = 1;
            await _refresh();
          },
          onUrlChange: (change) async {
            final changed = change.url;
            if (changed != null) {
              url = changed;
              await _refresh();
            }
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? true) {
              error = e.description;
              isLoading = false;
              notifyListeners();
            }
          },
        ),
      );
    if (initialUri != null) load(initialUri);
  }

  final int id;

  /// Reports a short message the UI should show (for example a blocked link).
  final void Function(String message) onNotice;

  late final WebViewController controller;

  String? url;
  String title = 'New tab';
  double progress = 0;
  bool isLoading = false;
  bool canGoBack = false;
  bool canGoForward = false;
  String? error;

  /// False for a fresh tab that has not opened anything yet (new-tab page).
  bool get hasPage => url != null;

  Future<NavigationDecision> _onNavigationRequest(NavigationRequest request) async {
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final decision = UrlPolicy.checkNavigation(request.url, NavSource.link);
    if (decision.isBlocked) {
      onNotice(decision.reason ?? 'That address was blocked.');
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  Future<void> _refresh() async {
    final pageTitle = await controller.getTitle();
    if (pageTitle != null && pageTitle.trim().isNotEmpty) {
      title = pageTitle.trim();
    }
    canGoBack = await controller.canGoBack();
    canGoForward = await controller.canGoForward();
    notifyListeners();
  }

  /// Opens an address already approved by [UrlPolicy].
  void load(Uri uri) {
    url = uri.toString();
    error = null;
    isLoading = true;
    progress = 0;
    controller.loadRequest(uri);
    notifyListeners();
  }

  Future<void> goBack() async {
    if (await controller.canGoBack()) await controller.goBack();
  }

  Future<void> goForward() async {
    if (await controller.canGoForward()) await controller.goForward();
  }

  Future<void> reload() => controller.reload();
}
