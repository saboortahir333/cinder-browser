/// Why a download did not finish, in words for the download list.
///
/// [reason] is WebView2's COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON (0 = none or
/// unknown); the numbering follows the SDK header and is pinned by a test.
({String message, bool cancelled}) describeDownloadInterruption(int reason) {
  switch (reason) {
    case 2:
      return (
        message: 'Windows would not let Cinder write the file there.',
        cancelled: false,
      );
    case 3:
      return (
        message: 'There is not enough free disk space.',
        cancelled: false,
      );
    case 4:
      return (message: 'The file name is too long.', cancelled: false);
    case 5:
      return (message: 'The file is too large for the disk.', cancelled: false);
    case 6:
      return (message: 'Blocked: the file looks malicious.', cancelled: false);
    case 8:
      return (message: 'Blocked by a policy on this PC.', cancelled: false);
    case 9:
      return (message: 'Blocked by Windows security check.', cancelled: false);
    case 1 || 7 || 10 || 11:
      return (message: 'The file could not be saved.', cancelled: false);
    case 12 || 13 || 14 || 15 || 16:
      return (message: 'The connection was lost.', cancelled: false);
    case 20:
      return (
        message: 'The site wants you to sign in first.',
        cancelled: false,
      );
    case 21:
      return (
        message: "The site's security certificate is not valid.",
        cancelled: false,
      );
    case 22:
      return (message: 'The site refused the download.', cancelled: false);
    case 17 || 18 || 19 || 23 || 24 || 25:
      return (
        message: 'The site sent an unexpected response.',
        cancelled: false,
      );
    case 26 || 27:
      return (message: 'Cancelled.', cancelled: true);
    case 28:
      return (message: 'Paused.', cancelled: false);
    case 29:
      return (
        message: 'The download process stopped unexpectedly.',
        cancelled: false,
      );
    default:
      return (message: 'The download did not finish.', cancelled: false);
  }
}
