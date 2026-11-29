import 'package:webview_flutter_windows/webview_flutter_windows.dart';

/// Whether a failed page load may mean "this site does not speak HTTPS" (the
/// only case in which Cinder offers to continue over plain HTTP).
///
/// WebView2 reports a navigation that turned into a file download as
/// `connectionAborted` (measured in the real app), so that error right after a
/// download started is a finished download, not a broken site. Without this, a
/// download from a site Cinder had upgraded from http to https popped up a
/// false "No secure connection" warning.
bool loadErrorMayMeanNoHttps({
  required WebErrorStatus error,
  required DateTime now,
  DateTime? lastDownloadStartedAt,
  Duration downloadWindow = const Duration(seconds: 10),
}) {
  if (error == WebErrorStatus.operationCanceled) return false;
  if (error == WebErrorStatus.connectionAborted &&
      lastDownloadStartedAt != null &&
      now.difference(lastDownloadStartedAt) < downloadWindow) {
    return false;
  }
  return true;
}
