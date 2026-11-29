import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';

/// What reading an import file produced.
class CsvImportResult {
  const CsvImportResult({
    required this.logins,
    required this.format,
    this.rows = 0,
    this.skippedNoPassword = 0,
    this.skippedBadSite = 0,
    this.skippedTooLong = 0,
    this.error,
  });

  const CsvImportResult.failure(String message)
    : logins = const [],
      format = '',
      rows = 0,
      skippedNoPassword = 0,
      skippedBadSite = 0,
      skippedTooLong = 0,
      error = message;

  final List<ImportedLogin> logins;

  /// "Chrome / Edge", "Firefox", "Bitwarden", ... or "CSV".
  final String format;

  /// Data rows in the file (without the header).
  final int rows;
  final int skippedNoPassword;

  /// Android apps and other entries that are not a web address.
  final int skippedBadSite;
  final int skippedTooLong;
  final String? error;

  bool get ok => error == null;
  int get skipped => skippedNoPassword + skippedBadSite + skippedTooLong;
}

/// Reads and writes the CSV files other browsers and password managers use.
///
/// Import understands the exports of Chrome, Edge, Firefox, Bitwarden,
/// 1Password, LastPass and Dashlane by column *name*, so column order and
/// extra columns do not matter. Export writes the Chrome/Edge layout
/// (`name,url,username,password,note`), which every one of them can import.
class PasswordCsv {
  PasswordCsv._();

  static const int maxChars = 25 * 1024 * 1024;
  static const int maxRows = 20000;
  static const int maxColumns = 64;

  // -- parsing --------------------------------------------------------------

  /// RFC 4180 reader: quoted fields, doubled quotes, line breaks inside quotes,
  /// CRLF / LF / CR line ends, optional byte-order mark. Returns `null` when
  /// the file is too large or has an unterminated quote.
  static List<List<String>>? parseRows(String text) {
    if (text.length > maxChars) return null;
    var s = text;
    if (s.startsWith('﻿')) s = s.substring(1);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var fieldWasQuoted = false;
    var i = 0;
    void endField() {
      row.add(field.toString());
      field.clear();
      fieldWasQuoted = false;
    }

    void endRow() {
      endField();
      // Skip completely empty lines.
      if (!(row.length == 1 && row[0].isEmpty)) {
        if (row.length > maxColumns) row = row.sublist(0, maxColumns);
        rows.add(row);
      }
      row = <String>[];
    }

    while (i < s.length) {
      final c = s[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < s.length && s[i + 1] == '"') {
            field.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        field.write(c);
        i++;
        continue;
      }
      if (c == '"' && field.isEmpty && !fieldWasQuoted) {
        inQuotes = true;
        fieldWasQuoted = true;
        i++;
      } else if (c == ',') {
        endField();
        i++;
      } else if (c == '\r' || c == '\n') {
        endRow();
        if (c == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        i++;
        if (rows.length > maxRows + 1) return null;
      } else {
        field.write(c);
        i++;
      }
    }
    if (inQuotes) return null;
    if (field.isNotEmpty || row.isNotEmpty || fieldWasQuoted) endRow();
    return rows;
  }

  static const Map<String, List<String>> _columns = {
    'url': ['url', 'login_uri', 'website', 'web site', 'origin', 'address', 'site', 'login uri'],
    'username': ['username', 'login_username', 'user name', 'user', 'login', 'email', 'e-mail', 'login name'],
    'password': ['password', 'login_password', 'pass'],
    'note': ['note', 'notes', 'extra', 'comments', 'comment'],
    'name': ['name', 'title'],
  };

  static int _find(List<String> header, String column) {
    for (final candidate in _columns[column]!) {
      final index = header.indexOf(candidate);
      if (index >= 0) return index;
    }
    return -1;
  }

  /// Turns a CSV export into logins ready for [PasswordVault.importLogins].
  static CsvImportResult parseImport(String text) {
    final rows = parseRows(text);
    if (rows == null) {
      return const CsvImportResult.failure(
        'That file is too large or is not a valid CSV file.',
      );
    }
    if (rows.isEmpty) {
      return const CsvImportResult.failure('That file is empty.');
    }
    final header = [for (final h in rows.first) h.trim().toLowerCase()];
    final urlCol = _find(header, 'url');
    final passCol = _find(header, 'password');
    final userCol = _find(header, 'username');
    final noteCol = _find(header, 'note');
    final nameCol = _find(header, 'name');
    if (passCol < 0 || (urlCol < 0 && nameCol < 0)) {
      return const CsvImportResult.failure(
        'This does not look like a password export. It needs "url" and '
        '"password" columns, as in a Chrome, Edge, Firefox or Bitwarden export.',
      );
    }
    final format = _detectFormat(header);
    final logins = <ImportedLogin>[];
    var noPassword = 0, badSite = 0, tooLong = 0;
    final dataRows = rows.length - 1;
    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      String cell(int index) =>
          index >= 0 && index < row.length ? row[index] : '';
      final password = cell(passCol);
      if (password.isEmpty) {
        noPassword++;
        continue;
      }
      var origin = urlCol >= 0 ? PasswordOrigin.fromLoose(cell(urlCol)) : null;
      if (origin == null && nameCol >= 0) {
        // Some exports leave "url" empty but name the site.
        final name = cell(nameCol).trim();
        if (RegExp(r'^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$').hasMatch(name)) {
          origin = PasswordOrigin.fromLoose(name);
        }
      }
      if (origin == null) {
        badSite++;
        continue;
      }
      final username = cell(userCol);
      final note = cell(noteCol);
      if (password.length > VaultEntry.maxPassword ||
          username.length > VaultEntry.maxUsername) {
        tooLong++;
        continue;
      }
      logins.add(
        ImportedLogin(
          origin: origin,
          username: username,
          password: password,
          note: note.length > VaultEntry.maxNote
              ? note.substring(0, VaultEntry.maxNote)
              : note,
        ),
      );
    }
    return CsvImportResult(
      logins: logins,
      format: format,
      rows: dataRows,
      skippedNoPassword: noPassword,
      skippedBadSite: badSite,
      skippedTooLong: tooLong,
    );
  }

  static String _detectFormat(List<String> h) {
    if (h.contains('login_uri')) return 'Bitwarden';
    if (h.contains('httprealm') || h.contains('formactionorigin')) {
      return 'Firefox';
    }
    if (h.contains('otpauth')) return '1Password';
    if (h.contains('grouping')) return 'LastPass';
    if (h.contains('username2')) return 'Dashlane';
    if (h.contains('name') && h.contains('url') && h.contains('username')) {
      return 'Chrome / Edge';
    }
    return 'CSV';
  }

  // -- writing --------------------------------------------------------------

  static const String exportHeader = 'name,url,username,password,note';

  /// The Chrome/Edge layout, CRLF line ends, no byte-order mark.
  static String export(Iterable<VaultEntry> logins) {
    final out = StringBuffer(exportHeader)..write('\r\n');
    for (final e in logins) {
      if (!e.isLiveLogin) continue;
      out
        ..write(_quote(PasswordOrigin.label(e.origin)))
        ..write(',')
        ..write(_quote('${e.origin}/'))
        ..write(',')
        ..write(_quote(e.username))
        ..write(',')
        ..write(_quote(e.password))
        ..write(',')
        ..write(_quote(e.note))
        ..write('\r\n');
    }
    return out.toString();
  }

  static String _quote(String value) {
    final needs =
        value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r') ||
        value.startsWith(' ') ||
        value.endsWith(' ');
    if (!needs) return value;
    return '"${value.replaceAll('"', '""')}"';
  }
}
