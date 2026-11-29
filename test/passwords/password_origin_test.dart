import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/password_origin.dart';

void main() {
  group('PasswordOrigin.of', () {
    test('normalises scheme, host case, default ports, path and query', () {
      expect(
        PasswordOrigin.of('HTTPS://Example.COM:443/login?next=/a#frag'),
        'https://example.com',
      );
      expect(PasswordOrigin.of('http://example.com:80/'), 'http://example.com');
      expect(
        PasswordOrigin.of('https://example.com:8443/x'),
        'https://example.com:8443',
      );
      expect(PasswordOrigin.of('https://example.com./'), 'https://example.com');
    });

    test('only ordinary web pages have an origin', () {
      for (final url in [
        '',
        'about:blank',
        'file:///C:/secret.txt',
        'data:text/html,<input type=password>',
        'javascript:alert(1)',
        'chrome-extension://abc/popup.html',
        'view-source:https://example.com',
        'https://app.cinder.local/page',
        'https://cinder.local/',
        'ftp://example.com/',
        'https:///nohost',
        'not a url',
      ]) {
        expect(PasswordOrigin.of(url), isNull, reason: url);
      }
    });

    test('internationalised hosts become punycode, however they are spelled', () {
      expect(PasswordOrigin.of('https://bücher.example/'), 'https://xn--bcher-kva.example');
      expect(PasswordOrigin.of('https://xn--bcher-kva.example/x'), 'https://xn--bcher-kva.example');
      expect(
        PasswordOrigin.matches(
          PasswordOrigin.of('https://bücher.example')!,
          PasswordOrigin.of('https://xn--bcher-kva.example')!,
        ),
        isTrue,
      );
    });

    test('rejects absurdly long input', () {
      expect(PasswordOrigin.of('https://example.com/${'a' * 9000}'), isNull);
    });
  });

  group('PasswordOrigin.fromLoose', () {
    test('adds https:// to a bare host and drops the path', () {
      expect(PasswordOrigin.fromLoose('example.com'), 'https://example.com');
      expect(
        PasswordOrigin.fromLoose('  example.com/login?x=1 '),
        'https://example.com',
      );
      expect(
        PasswordOrigin.fromLoose('http://example.com/a'),
        'http://example.com',
      );
      expect(
        PasswordOrigin.fromLoose('localhost:8080/app'),
        'https://localhost:8080',
      );
    });

    test('refuses things that are not web sites', () {
      expect(PasswordOrigin.fromLoose(''), isNull);
      expect(PasswordOrigin.fromLoose('android://hash@com.example.app/'), isNull);
      expect(PasswordOrigin.fromLoose('javascript:alert(1)'), isNull);
      expect(PasswordOrigin.fromLoose('file:///etc/passwd'), isNull);
    });
  });

  group('PasswordOrigin.matches', () {
    test('same origin matches, www is the same site', () {
      expect(
        PasswordOrigin.matches('https://example.com', 'https://example.com'),
        isTrue,
      );
      expect(
        PasswordOrigin.matches('https://example.com', 'https://www.example.com'),
        isTrue,
      );
      expect(
        PasswordOrigin.matches('https://www.example.com', 'https://example.com'),
        isTrue,
      );
    });

    test('different host, port or subdomain never matches', () {
      expect(
        PasswordOrigin.matches('https://example.com', 'https://evil.com'),
        isFalse,
      );
      expect(
        PasswordOrigin.matches('https://example.com', 'https://example.com.evil.com'),
        isFalse,
      );
      expect(
        PasswordOrigin.matches('https://example.com', 'https://accounts.example.com'),
        isFalse,
      );
      expect(
        PasswordOrigin.matches('https://example.com', 'https://example.com:8443'),
        isFalse,
      );
      expect(
        PasswordOrigin.matches('https://a.github.io', 'https://b.github.io'),
        isFalse,
      );
    });

    test('https logins are never offered on http (no downgrade)', () {
      expect(
        PasswordOrigin.matches('https://example.com', 'http://example.com'),
        isFalse,
      );
    });

    test('http logins may move to https (upgrade)', () {
      expect(
        PasswordOrigin.matches('http://example.com', 'https://example.com'),
        isTrue,
      );
    });

    test('garbage never matches', () {
      expect(PasswordOrigin.matches('', 'https://example.com'), isFalse);
      expect(PasswordOrigin.matches('https://example.com', ''), isFalse);
      expect(PasswordOrigin.matches('about:blank', 'about:blank'), isFalse);
    });
  });

  test('label hides www', () {
    expect(PasswordOrigin.label('https://www.example.com'), 'example.com');
    expect(PasswordOrigin.label('https://example.com:8443'), 'example.com');
  });
}
