import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/browser/popup_policy.dart';

void main() {
  group('decidePopup', () {
    test('a click on a target=_blank link opens a tab', () {
      final d = decidePopup(
        url: 'https://example.com/file.pdf',
        userInitiated: true,
      );
      expect(d.action, PopupAction.openInTab);
      expect(d.url, 'https://example.com/file.pdf');
    });

    test(
      'plain http opens too (the request filter decides about upgrading)',
      () {
        final d = decidePopup(url: 'http://example.com/a', userInitiated: true);
        expect(d.action, PopupAction.openInTab);
      },
    );

    test('a script that opens a window on its own is held back', () {
      final d = decidePopup(
        url: 'https://ads.example.net/x',
        userInitiated: false,
      );
      expect(d.action, PopupAction.blockedPopup);
      expect(d.url, 'https://ads.example.net/x');
    });

    test('empty and about:blank windows are ignored', () {
      for (final url in ['', '   ', 'about:blank']) {
        expect(
          decidePopup(url: url, userInitiated: true).action,
          PopupAction.ignore,
          reason: url,
        );
      }
    });

    test('page-supplied unsafe schemes never open', () {
      for (final url in [
        'javascript:alert(1)',
        'data:text/html,<script>1</script>',
        'file:///C:/Windows/system32/calc.exe',
        'view-source:https://example.com/',
        'ms-msdt:/id',
        'blob:https://example.com/uuid',
      ]) {
        final d = decidePopup(url: url, userInitiated: true);
        expect(d.action, PopupAction.ignore, reason: url);
        expect(d.url, isEmpty, reason: url);
      }
    });

    test('credentials in the address are refused with a reason', () {
      final d = decidePopup(
        url: 'https://bank.com@evil.example/login',
        userInitiated: true,
      );
      expect(d.action, PopupAction.ignore);
      expect(d.reason, isNotNull);
    });

    test('very long addresses are refused', () {
      final d = decidePopup(
        url: 'https://example.com/${'a' * 9000}',
        userInitiated: true,
      );
      expect(d.action, PopupAction.ignore);
    });

    test('the address is normalised before it is opened', () {
      final d = decidePopup(
        url: '  https://Example.COM/Path  ',
        userInitiated: true,
      );
      expect(d.action, PopupAction.openInTab);
      expect(d.url, startsWith('https://example.com/'));
    });
  });
}
