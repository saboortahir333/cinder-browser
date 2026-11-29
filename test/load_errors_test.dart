import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/browser/load_errors.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12, 0, 0);

  test(
    'an abort right after a download started is not a site without HTTPS',
    () {
      expect(
        loadErrorMayMeanNoHttps(
          error: WebErrorStatus.connectionAborted,
          now: now,
          lastDownloadStartedAt: now.subtract(const Duration(seconds: 1)),
        ),
        isFalse,
      );
    },
  );

  test('an abort with no recent download still counts', () {
    expect(
      loadErrorMayMeanNoHttps(
        error: WebErrorStatus.connectionAborted,
        now: now,
      ),
      isTrue,
    );
    expect(
      loadErrorMayMeanNoHttps(
        error: WebErrorStatus.connectionAborted,
        now: now,
        lastDownloadStartedAt: now.subtract(const Duration(minutes: 5)),
      ),
      isTrue,
    );
  });

  test('a canceled navigation (Stop, app cancel) never counts', () {
    expect(
      loadErrorMayMeanNoHttps(
        error: WebErrorStatus.operationCanceled,
        now: now,
      ),
      isFalse,
    );
  });

  test('real connection failures still count, even next to a download', () {
    for (final error in [
      WebErrorStatus.cannotConnect,
      WebErrorStatus.timeout,
      WebErrorStatus.connectionReset,
      WebErrorStatus.serverUnreachable,
      WebErrorStatus.certificateIsInvalid,
    ]) {
      expect(
        loadErrorMayMeanNoHttps(
          error: error,
          now: now,
          lastDownloadStartedAt: now.subtract(const Duration(seconds: 1)),
        ),
        isTrue,
        reason: error.name,
      );
    }
  });
}
