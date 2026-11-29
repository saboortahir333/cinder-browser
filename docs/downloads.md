# Downloads and new windows

How a download starts in Cinder, and the bug that used to stop many of them.

## What happens now

1. A page starts a download in one of the usual ways: a link with a
   `Content-Disposition: attachment` reply, a link or script with a `download`
   attribute (including `blob:` and `data:` addresses), a file type the engine
   does not display, a form POST that answers with a file, or a new window
   (`target="_blank"` / `window.open`) that loads a file.
2. WebView2 raises *download starting*; the plugin lets the transfer run and
   reports start, progress, completion or interruption to `DownloadService`.
3. The window shows "Downloading ..." with a **Show** button, then
   "Downloaded ..." with **Show in folder** (or the reason it failed). The
   toolbar badge counts running transfers; the list is under **Downloads**
   (Ctrl+J) with a Show in folder button per finished file.

## The bug that made downloads "do nothing"

Cinder denied every new-window request (`setPopupWindowPolicy(deny)`) and the
plugin dropped them without telling anyone. Many sites start a download from a
new window: a **Download** link with `target="_blank"`, or a button that calls
`window.open(fileUrl)`. For those, the file was never even requested (the
test server saw no request at all). Same-window downloads were never affected.

Fixes, all covered by tests:

* `third_party/webview_flutter_windows` is a vendored copy of the plugin with
  two additions: `onNewWindowRequested` (address + whether a click caused it)
  and an *interrupted download* event. See its CHANGELOG.
* `lib/browser/popup_policy.dart` decides each request: a click opens a tab
  (the address goes through `UrlPolicy` like any link); a script opening a
  window with no click is blocked with a "Blocked a pop-up" notice and an
  **Open** button; empty, `about:blank` and unsafe-scheme requests are ignored.
* A pop-up tab that only started a download is taken out of the tab strip (as
  other browsers close it) but kept alive until the transfer ends, because the
  transfer belongs to that tab's WebView2.
* An interrupted download (blocked by Windows, disk full, connection lost) is
  shown as failed with the reason instead of staying "downloading" forever.
* `data:` downloads no longer store their whole content as the "address".

## Known limits

* A plain link to an audio/video/PDF file plays or shows inline, exactly like
  Chrome and Firefox; use the `download` attribute or "Save link as" for a file.
* New windows open as tabs, not as separate windows, so a page that depends on
  `window.opener` (some pop-up sign-in flows) cannot talk to its opener.
* Transfers cannot be paused or cancelled from the list (not exposed by the
  plugin); files go to the folder WebView2 chooses (your Windows Downloads
  folder).

## Testing

* `flutter test test/popup_policy_test.dart test/download_errors_test.dart test/download_paths_test.dart`
* Real app against every pattern (needs a desktop session; writes and then
  removes a few small files in your Downloads folder):
  `flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/downloads_e2e_test.dart`
