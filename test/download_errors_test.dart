import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/utils/download_errors.dart';

/// The numbers are WebView2's COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON values,
/// taken from the SDK header (Microsoft.Web.WebView2 1.0.3967.48). A drift in
/// the numbering would show the wrong explanation, so the key ones are pinned.
void main() {
  test('names the common causes in plain words', () {
    expect(describeDownloadInterruption(3).message, contains('disk space'));
    expect(describeDownloadInterruption(4).message, contains('too long'));
    expect(describeDownloadInterruption(6).message, contains('malicious'));
    expect(describeDownloadInterruption(8).message, contains('policy'));
    expect(describeDownloadInterruption(9).message, contains('security'));
    expect(describeDownloadInterruption(14).message, contains('connection'));
    expect(describeDownloadInterruption(20).message, contains('sign in'));
    expect(describeDownloadInterruption(22).message, contains('refused'));
  });

  test('a user cancel is a cancel, every other reason is a failure', () {
    expect(describeDownloadInterruption(26).cancelled, isTrue);
    expect(describeDownloadInterruption(27).cancelled, isTrue);
    for (var reason = 0; reason <= 29; reason++) {
      if (reason == 26 || reason == 27) continue;
      expect(
        describeDownloadInterruption(reason).cancelled,
        isFalse,
        reason: '$reason',
      );
    }
  });

  test('every known and unknown reason gets a sentence', () {
    for (var reason = -1; reason <= 40; reason++) {
      final text = describeDownloadInterruption(reason).message;
      expect(text, isNotEmpty, reason: '$reason');
      expect(text, endsWith('.'), reason: '$reason');
    }
  });
}
