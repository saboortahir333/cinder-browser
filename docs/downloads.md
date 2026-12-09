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

## The Downloads window

`lib/ui/downloads/downloads_window.dart` (Ctrl+J, or **Downloads** in the menu).
A glass-look panel (the shared `ScreenFrame` that History and Bookmarks use too:
a nearly opaque tinted gradient, a faint accent glow and a hairline edge, with no
backdrop blur; high-contrast themes stay solid) with:

* a live summary ("2 downloading · 5.2 MB/s"), progress bars with size, speed
  and time left, and a per-file kind icon;
* search (name or address) and **All / Active / Completed / Failed** tabs with
  counts, and sections for Today, Yesterday, Earlier this week and Older;
* per file: **Open file**, **Show in folder**, **Copy link** (web addresses
  only) and **Remove from list**; **Clear finished** keeps running transfers;
* problems ("That file is no longer there.") appear inside the window, because a
  snack bar would sit behind it.

Wording, grouping and filtering live in `lib/utils/download_format.dart`; tests
are `test/download_format_test.dart` and `test/downloads_window_test.dart`.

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
* Files go to the folder WebView2 chooses (your Windows Downloads folder).
* A paused download is not saved anywhere: if Cinder closes while it is paused
  (or running), it is listed as failed with "Cinder closed before this
  finished." and has to be started again from the site.
* Closing a tab stops the downloads it started (they are listed as "Stopped when
  its tab was closed."). Other browsers keep them going; Cinder does not, so
  that no hidden page keeps running after its tab is gone.
* A tab with a running or paused download is never put to sleep by the memory
  saver (sleeping would end the transfer). **Put tab to sleep** on such a tab
  does nothing.

## Pause, resume and cancel

Each running download has **Pause** and **Cancel** buttons in the Downloads
window; a paused one has **Resume** and **Cancel**. The list shows paused
transfers as "Paused" with a still bar, and the summary reads like
"1 downloading · 2.0 MB/s · 2 paused". **Clear finished** keeps paused items.

How it works:

* Native side (`third_party/webview_flutter_windows/windows/webview.cc`): the
  `ICoreWebView2DownloadOperation` of each download is kept, keyed by its result
  file path, until it completes or is interrupted for good. `pauseDownload`,
  `resumeDownload` and `cancelDownload` are method-channel calls
  (`webview_bridge.cc`) that return whether WebView2 accepted the command.
  WebView2 reports a pause as an interruption with reason `USER_PAUSED` (28);
  that is kept, not forgotten. Cancelling a paused download produces its own
  `USER_CANCELED` (26) event, because WebView2 sends none for it.
* Dart side (`lib/services/download_service.dart`): `pause`, `resume` and
  `cancel` return null on success or a message to show, never throw, and are
  idempotent. The list updates at once (optimistic) and a late progress event
  cannot undo a pause. Events for a finished download are ignored.
  `DownloadControl` ties a download to the tab that owns it, so a tab that was
  woken up (its controller is replaced) still controls its downloads.
* A pop-up tab kept alive for a download is released as soon as that tab has no
  live downloads left (`DownloadService.liveCountFor`), including after a cancel.

**Not run on a real WebView2 in development:** the C++ was written without a
Windows compiler on hand, so the first compile happens in CI (`windows-build`
job, see `docs/ci.md`). If WebView2 refuses a command the buttons simply report
"could not pause" and the download carries on.

## Testing

* `flutter test test/download_control_test.dart test/downloads_window_test.dart`
* `flutter test test/popup_policy_test.dart test/download_errors_test.dart test/download_paths_test.dart`
* Real app against every pattern (needs a desktop session; writes and then
  removes a few small files in your Downloads folder):
  `flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/downloads_e2e_test.dart`
