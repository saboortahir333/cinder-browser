import 'package:saboor_browser/browser/url_policy.dart';

/// What to do with a page's request for a new window (`target="_blank"`,
/// `window.open(...)`, a form with a target, ...).
///
/// Cinder never creates a separate native window for these: a request that came
/// from a click opens as a tab, and one that script raised on its own is held
/// back like any browser's pop-up blocker does. Opening the tab matters beyond
/// convenience, because many sites start a download from a new window (a
/// "Download" link with `target="_blank"`, or `window.open(fileUrl)`); dropping
/// the request meant the file was never even requested.
enum PopupAction {
  /// Open [PopupDecision.url] in a new tab.
  openInTab,

  /// A script opened it without a click: do not open it, but tell the user.
  blockedPopup,

  /// Not something Cinder will open (empty, `about:blank`, an unsafe scheme).
  ignore,
}

class PopupDecision {
  const PopupDecision._(this.action, {this.url = '', this.reason});

  const PopupDecision.open(String url)
    : this._(PopupAction.openInTab, url: url);
  const PopupDecision.blockedPopup(String url)
    : this._(PopupAction.blockedPopup, url: url);
  const PopupDecision.ignore([String? reason])
    : this._(PopupAction.ignore, reason: reason);

  final PopupAction action;

  /// The validated, normalised address (for [PopupAction.openInTab] and
  /// [PopupAction.blockedPopup]).
  final String url;

  /// Why a request was ignored, when the user should hear about it.
  final String? reason;
}

/// Decides a new-window request. [url] is page supplied and therefore goes
/// through [UrlPolicy] exactly like a link does; [userInitiated] is WebView2's
/// user-gesture flag.
PopupDecision decidePopup({required String url, required bool userInitiated}) {
  final trimmed = url.trim();
  // `window.open('')` / `about:blank` opens an empty window the page then
  // scripts through its return value, which a tab cannot offer.
  if (trimmed.isEmpty || trimmed == 'about:blank') {
    return const PopupDecision.ignore();
  }
  final decision = UrlPolicy.checkNavigation(trimmed, NavSource.link);
  if (decision.isBlocked || decision.kind != NavKind.web) {
    return PopupDecision.ignore(decision.reason);
  }
  return userInitiated
      ? PopupDecision.open(decision.url)
      : PopupDecision.blockedPopup(decision.url);
}
