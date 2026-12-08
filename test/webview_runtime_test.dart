import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/webview_runtime.dart';

void main() {
  RuntimeStatus status(String? v) => assessWebViewRuntime(v).status;

  group('assessWebViewRuntime', () {
    test('the threshold is Chromium 131, where hybrid ML-KEM TLS became default', () {
      expect(kMinPostQuantumTlsMajor, 131);
    });

    test('a runtime at or above 131 is current', () {
      for (final v in [
        '131.0.2903.51',
        '131.0.0.0',
        '131',
        '132.0.2957.140',
        '140.1.2.3',
        '200.0.0.0',
        '1000.0.0.0',
      ]) {
        expect(status(v), RuntimeStatus.current, reason: v);
      }
    });

    test('a runtime below 131 is outdated', () {
      for (final v in [
        '130.0.2849.80',
        '124.0.2478.51',
        '109.0.1518.140',
        '99.0.1150.30',
        '9.0.0.0',
        '1.0.0.0',
      ]) {
        expect(status(v), RuntimeStatus.outdated, reason: v);
      }
    });

    test('the boundary is exact', () {
      expect(status('130.9999.9999.9999'), RuntimeStatus.outdated);
      expect(status('131.0.0.0'), RuntimeStatus.current);
    });

    test('reports the major version and the version text', () {
      final a = assessWebViewRuntime('  130.0.2849.80  ');
      expect(a.major, 130);
      expect(a.version, '130.0.2849.80');
    });

    test('preview builds with a channel name are read by their version', () {
      expect(status('133.0.3000.0 canary'), RuntimeStatus.current);
      expect(status('129.0.2792.1 dev'), RuntimeStatus.outdated);
      expect(status('131.0.2903.51\tbeta'), RuntimeStatus.current);
    });

    test('a missing runtime or unreadable text says nothing', () {
      for (final v in <String?>[
        null,
        '',
        '   ',
        'abc',
        'v131.0.0.0',
        '131abc',
        '.131',
        '-1.0.0.0',
        '0.0.0.0',
        '0',
        '12345.0.0.0', // five digits is not a Chromium version
        'unknown',
        '١٣١.0.0.0', // Arabic-Indic digits are not digits here
      ]) {
        final a = assessWebViewRuntime(v);
        expect(a.status, RuntimeStatus.unknown, reason: '$v');
        expect(a.major, isNull);
        expect(a.notice, isNull);
      }
    });

    test('never throws on odd input', () {
      for (final v in [
        'x' * 100000,
        '9' * 100000,
        '\u0000',
        '131.\n.0',
        '🙂',
      ]) {
        expect(() => assessWebViewRuntime(v), returnsNormally);
      }
    });
  });

  group('the notice', () {
    test('only an outdated runtime gets one, and it names the version', () {
      final old = assessWebViewRuntime('124.0.2478.51');
      expect(old.notice, contains('124.0.2478.51'));
      expect(old.notice, contains('out of date'));
      expect(old.notice, contains('security'));
      expect(old.notice, contains('quantum'));

      expect(assessWebViewRuntime('131.0.2903.51').notice, isNull);
      expect(assessWebViewRuntime(null).notice, isNull);
    });

    test('the update link is a plain https Microsoft page', () {
      final uri = Uri.parse(kWebView2UpdateUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, 'developer.microsoft.com');
      expect(uri.hasQuery, isFalse);
      expect(uri.userInfo, isEmpty);
    });
  });
}
