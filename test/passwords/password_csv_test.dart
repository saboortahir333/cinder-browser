import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/password_csv.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';

void main() {
  group('CSV reader', () {
    test('plain, quoted, doubled quotes, commas and line breaks in fields', () {
      final rows = PasswordCsv.parseRows(
        'a,b,c\r\n1,"two, with comma","say ""hi"""\r\n"multi\nline",x,\r\n',
      )!;
      expect(rows, [
        ['a', 'b', 'c'],
        ['1', 'two, with comma', 'say "hi"'],
        ['multi\nline', 'x', ''],
      ]);
    });

    test('handles BOM, LF and CR line ends and a missing final newline', () {
      expect(PasswordCsv.parseRows('﻿a,b\n1,2'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(PasswordCsv.parseRows('a,b\r1,2\r'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
    });

    test('skips blank lines; an unterminated quote is an error', () {
      expect(PasswordCsv.parseRows('a\n\n\nb\n'), [
        ['a'],
        ['b'],
      ]);
      expect(PasswordCsv.parseRows('a,"unterminated\n1,2'), isNull);
    });

    test('refuses a file that is far too large', () {
      expect(PasswordCsv.parseRows('x' * (PasswordCsv.maxChars + 1)), isNull);
    });
  });

  group('import', () {
    test('Chrome / Edge export', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password,note\r\n'
        'example.com,https://example.com/login,ann,pw1,work\r\n'
        'bank,https://www.bank.example/,bob,"p,w""2",\r\n',
      );
      expect(r.ok, isTrue);
      expect(r.format, 'Chrome / Edge');
      expect(r.logins, hasLength(2));
      expect(r.logins[0].origin, 'https://example.com');
      expect(r.logins[0].note, 'work');
      expect(r.logins[1].password, 'p,w"2');
    });

    test('older Chrome export without a note column', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password\nexample.com,https://example.com/,ann,pw\n',
      );
      expect(r.logins.single.origin, 'https://example.com');
      expect(r.logins.single.note, '');
    });

    test('Firefox export', () {
      final r = PasswordCsv.parseImport(
        '"url","username","password","httpRealm","formActionOrigin","guid","timeCreated","timeLastUsed","timePasswordChanged"\n'
        '"https://example.com","ann","pw","","https://example.com","{abc}","1","2","3"\n',
      );
      expect(r.format, 'Firefox');
      expect(r.logins.single.username, 'ann');
    });

    test('Bitwarden export (other columns ignored, non-logins skipped)', () {
      final r = PasswordCsv.parseImport(
        'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
        ',,login,Example,my note,,0,https://example.com/,ann,pw,\n'
        ',,note,A secure note,secret text,,0,,,,\n',
      );
      expect(r.format, 'Bitwarden');
      expect(r.logins, hasLength(1));
      expect(r.logins.single.note, 'my note');
      expect(r.skippedNoPassword, 1);
    });

    test('1Password and LastPass layouts', () {
      final op = PasswordCsv.parseImport(
        'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
        'Ex,https://example.com,ann,pw,,0,0,,hello\n',
      );
      expect(op.format, '1Password');
      expect(op.logins.single.note, 'hello');
      final lp = PasswordCsv.parseImport(
        'url,username,password,totp,extra,name,grouping,fav\n'
        'https://example.com,ann,pw,,note here,Ex,,0\n',
      );
      expect(lp.format, 'LastPass');
      expect(lp.logins.single.note, 'note here');
    });

    test('Android apps and unusable sites are skipped and counted', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password,note\n'
        'app,android://abc@com.example.app/,ann,pw,\n'
        'x,javascript:alert(1),ann,pw,\n'
        'ok,https://example.com,ann,pw,\n'
        'blank,https://nopass.example,ann,,\n',
      );
      expect(r.logins, hasLength(1));
      expect(r.skippedBadSite, 2);
      expect(r.skippedNoPassword, 1);
      expect(r.rows, 4);
    });

    test('a bare host in the url column becomes https', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password\nx,example.com/login,ann,pw\n',
      );
      expect(r.logins.single.origin, 'https://example.com');
    });

    test('the site name is used when the url is empty', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password\nexample.com,,ann,pw\n',
      );
      expect(r.logins.single.origin, 'https://example.com');
    });

    test('files that are not password exports are refused with a reason', () {
      expect(PasswordCsv.parseImport('').ok, isFalse);
      expect(PasswordCsv.parseImport('a,b,c\n1,2,3\n').ok, isFalse);
      expect(PasswordCsv.parseImport('name,url\nx,https://e.com\n').ok, isFalse);
      expect(PasswordCsv.parseImport('a,"b\n').ok, isFalse);
      expect(PasswordCsv.parseImport('a,b,c\n1,2,3\n').error, contains('password'));
    });

    test('too-long values are skipped, not truncated', () {
      final r = PasswordCsv.parseImport(
        'name,url,username,password\nx,https://example.com,ann,${'p' * 5000}\n',
      );
      expect(r.logins, isEmpty);
      expect(r.skippedTooLong, 1);
    });

    test('import results can be stored in a vault', () {
      final vault = PasswordVault.memory();
      final parsed = PasswordCsv.parseImport(
        'name,url,username,password\nx,https://example.com,ann,pw\n',
      );
      final report = vault.importLogins(parsed.logins);
      expect(report.added, 1);
      expect(vault.findLogin('https://example.com', 'ann')!.password, 'pw');
    });
  });

  group('export', () {
    VaultEntry login(String origin, String user, String pw, {String note = ''}) =>
        VaultEntry(
          id: VaultEntry.newId(),
          type: EntryType.login,
          origin: origin,
          username: user,
          password: pw,
          note: note,
          createdAt: 1,
          updatedAt: 1,
        );

    test('writes the Chrome layout with CRLF', () {
      final csv = PasswordCsv.export([
        login('https://www.example.com', 'ann', 'pw', note: 'n'),
      ]);
      expect(csv, 'name,url,username,password,note\r\nexample.com,https://www.example.com/,ann,pw,n\r\n');
    });

    test('quotes commas, quotes and line breaks', () {
      final csv = PasswordCsv.export([
        login('https://example.com', 'a,b', 'say "hi"', note: 'l1\nl2'),
      ]);
      expect(csv, contains('"a,b"'));
      expect(csv, contains('"say ""hi"""'));
      expect(csv, contains('"l1\nl2"'));
    });

    test('export then import gives the same logins back', () {
      final original = [
        login('https://example.com', 'ann', 'p,w"1', note: 'a\nb'),
        login('http://localhost:8080', '', 'pw2'),
        login(PasswordOrigin.of('https://bücher.example')!, 'bob', 'pä ss'),
      ];
      final back = PasswordCsv.parseImport(PasswordCsv.export(original));
      expect(back.ok, isTrue);
      expect(back.logins, hasLength(3));
      expect(back.logins[2].origin, 'https://xn--bcher-kva.example');
      for (var i = 0; i < 3; i++) {
        expect(back.logins[i].origin, original[i].origin);
        expect(back.logins[i].username, original[i].username);
        expect(back.logins[i].password, original[i].password);
        expect(back.logins[i].note, original[i].note);
      }
    });

    test('deleted logins are never exported', () {
      final e = login('https://example.com', 'ann', 'pw');
      final csv = PasswordCsv.export([e.asTombstone(5)]);
      expect(csv, 'name,url,username,password,note\r\n');
    });
  });
}
