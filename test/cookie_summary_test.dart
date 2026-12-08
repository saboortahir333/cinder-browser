import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/cookie_summary.dart';

import 'support/fake_cdp.dart';

Map<String, dynamic> _cookie(
  String name, {
  String domain = 'example.com',
  String path = '/',
  Object? expires = -1,
  bool session = true,
  bool secure = false,
  bool httpOnly = false,
  String sameSite = 'Lax',
}) => {
  'name': name,
  'value': 'SECRET-TOKEN-$name',
  'domain': domain,
  'path': path,
  'expires': expires,
  'size': 20,
  'httpOnly': httpOnly,
  'secure': secure,
  'session': session,
  'sameSite': sameSite,
};

void main() {
  group('parseCookieSummary', () {
    test('counts and describes the cookies, sorted by domain then name', () {
      final s = parseCookieSummary({
        'cookies': [
          _cookie('b', domain: '.example.com'),
          _cookie('a', domain: 'www.example.com', secure: true, httpOnly: true, session: false, expires: 1900000000),
          _cookie('a', domain: '.example.com'),
        ],
      });
      expect(s.total, 3);
      expect([for (final c in s.cookies) '${c.domain}:${c.name}'], [
        '.example.com:a',
        '.example.com:b',
        'www.example.com:a',
      ]);
      final persistent = s.cookies.last;
      expect(persistent.secure, isTrue);
      expect(persistent.httpOnly, isTrue);
      expect(persistent.session, isFalse);
      expect(persistent.expires, DateTime.fromMillisecondsSinceEpoch(1900000000 * 1000, isUtc: true));
      expect(s.sessionCount, 2);
      expect(s.domainCount, 2);
      expect(s.truncated, isFalse);
    });

    test('a cookie value never reaches the summary', () {
      final s = parseCookieSummary({
        'cookies': [_cookie('sid'), _cookie('csrf')],
      });
      // The class has no field for it; make sure nothing carries it by accident.
      final everything = [
        for (final c in s.cookies) [c.name, c.domain, c.path, c.sameSite, '${c.expires}'].join('|'),
      ].join('\n');
      expect(everything, isNot(contains('SECRET-TOKEN')));
    });

    test('session cookies are recognised by either marker', () {
      final s = parseCookieSummary({
        'cookies': [_cookie('x', session: false, expires: -1), _cookie('y', session: true, expires: 1900000000)],
      });
      expect(s.cookies.every((c) => c.session), isTrue);
    });

    test('no cookies is an empty summary', () {
      final s = parseCookieSummary({'cookies': []});
      expect(s.total, 0);
      expect(s.cookies, isEmpty);
    });

    test('names from the site are cleaned and bounded', () {
      final rlo = String.fromCharCode(0x202E);
      final s = parseCookieSummary({
        'cookies': [_cookie('na${rlo}me\n${'x' * 500}', domain: 'a.test')],
      });
      expect(s.cookies.single.name, startsWith('name'));
      expect(s.cookies.single.name, isNot(contains(rlo)));
      expect(s.cookies.single.name.length, lessThanOrEqualTo(128));
    });

    test('the listed cookies are capped but the count is complete', () {
      final s = parseCookieSummary({
        'cookies': [for (var i = 0; i < 700; i++) _cookie('c$i')],
      });
      expect(s.total, 700);
      expect(s.cookies.length, CookieSummary.maxListed);
      expect(s.truncated, isTrue);
    });

    test('malformed entries are skipped, odd expiry values are dropped', () {
      final s = parseCookieSummary({
        'cookies': [
          5,
          null,
          'x',
          {'name': 7},
          {},
          _cookie('ok', session: false, expires: 1e30),
          _cookie('ok2', session: false, expires: double.nan),
        ],
      });
      expect(s.total, 2);
      expect(s.cookies.every((c) => c.expires == null), isTrue);
    });

    test('anything that is not a reply is an empty summary', () {
      for (final bad in <Object?>[null, 3, 'x', [], {'cookies': 'no'}, {'cookies': {}}]) {
        expect(parseCookieSummary(bad).total, 0, reason: '$bad');
      }
    });

    test('random garbage never throws', () {
      final r = Random(3);
      Object? junk(int d) {
        switch (r.nextInt(d > 2 ? 3 : 6)) {
          case 0:
            return r.nextInt(1 << 20);
          case 1:
            return String.fromCharCodes(List.generate(r.nextInt(20), (_) => r.nextInt(0x2fff)));
          case 2:
            return null;
          case 3:
            return List.generate(r.nextInt(5), (_) => junk(d + 1));
          default:
            return {
              for (final k in ['cookies', 'name', 'domain', 'expires', 'session', 'secure'])
                if (r.nextBool()) k: junk(d + 1),
            };
        }
      }

      for (var i = 0; i < 3000; i++) {
        expect(() => parseCookieSummary(junk(0)), returnsNormally);
      }
    });
  });

  group('readCookieSummary', () {
    late FakeCdp cdp;
    setUp(() => cdp = FakeCdp());

    test('asks the engine for this origin only, and parses the answer', () async {
      cdp.replies['Network.getCookies'] = {
        'cookies': [_cookie('a'), _cookie('b')],
      };
      final s = await readCookieSummary(transport: cdp, url: 'https://example.com/some/page?q=1');
      expect(s!.total, 2);
      final call = cdp.of('Network.getCookies').single;
      expect(call.params, {
        'urls': ['https://example.com'],
      });
    });

    test('only http(s) pages are read', () async {
      for (final url in ['cinder://newtab', 'file:///a', 'about:blank', '']) {
        expect(await readCookieSummary(transport: cdp, url: url), isNull, reason: url);
      }
      expect(cdp.calls, isEmpty);
    });

    test('a closed connection, a refusal and a hung page all give null, not an error', () async {
      cdp.open = false;
      expect(await readCookieSummary(transport: cdp, url: 'https://a.test/'), isNull);
      cdp.open = true;
      cdp.failures.add('Network.getCookies');
      expect(await readCookieSummary(transport: cdp, url: 'https://a.test/'), isNull);
      cdp.failures.clear();
      cdp.hangs.add('Network.getCookies');
      expect(
        await readCookieSummary(transport: cdp, url: 'https://a.test/', timeout: const Duration(milliseconds: 50)),
        isNull,
      );
    });
  });

  group('nothing is kept', () {
    final src = File('lib/security/cookie_summary.dart').readAsStringSync();

    test('the reader imports nothing that can store data', () {
      final imports = RegExp(r"import '([^']+)'").allMatches(src).map((m) => m[1]!).toList();
      expect(imports, containsAll(['dart:async']));
      for (final i in imports) {
        expect(
          i,
          anyOf(
            'dart:async',
            'package:saboor_browser/rendering/cdp_connection.dart',
            'package:saboor_browser/security/connection_security.dart',
            'package:saboor_browser/security/site_data.dart',
          ),
          reason: 'cookie_summary.dart must stay a pure in-memory reader',
        );
      }
      expect(src, isNot(contains('dart:io')));
      expect(src.toLowerCase(), isNot(contains('supabase')));
      expect(src, isNot(contains('SharedPreferences')));
      expect(src, isNot(contains('PrefsStore')));
    });

    test('the cookie value is never read', () {
      // Only comments may mention it; no code reads a "value" key.
      final code = src.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
      expect(RegExp(r"\[\s*'value'\s*\]").hasMatch(code), isFalse);
    });

    test('the panel gets the cookies as a one-shot read, not from a store', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('readCookieSummary(transport: t, url: url)'));
    });
  });
}
