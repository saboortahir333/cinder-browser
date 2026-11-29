import 'dart:math';

import 'package:saboor_browser/passwords/password_origin.dart';

/// What a vault record is.
enum EntryType {
  /// A saved login (site, user name, password, note).
  login,

  /// "Never offer to save passwords for this site".
  never,
}

/// One record of the password vault. Immutable: every change makes a copy with
/// a new [updatedAt], which is what sync uses to decide which copy is newer.
///
/// Deleting does not erase a record, it turns it into a *tombstone*
/// ([deleted]) with the secrets removed, so that other devices learn about the
/// deletion instead of re-uploading their stale copy.
///
/// The password is never part of [toString], so a stray `print`, log line or
/// exception message cannot leak it.
class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.type,
    required this.origin,
    this.username = '',
    this.password = '',
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
    this.usedAt,
    this.deleted = false,
  });

  static const int maxUsername = 1024;
  static const int maxPassword = 4096;
  static const int maxNote = 4096;

  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  final String id;
  final EntryType type;

  /// Normalised origin (see [PasswordOrigin.of]).
  final String origin;
  final String username;
  final String password;
  final String note;

  /// Milliseconds since the epoch (UTC).
  final int createdAt;
  final int updatedAt;
  final int? usedAt;
  final bool deleted;

  bool get isLogin => type == EntryType.login;
  bool get isLiveLogin => isLogin && !deleted;
  bool get isLiveNever => type == EntryType.never && !deleted;

  /// A fresh random record id (128 bits). Ids are visible to the sync server,
  /// so they carry no information about the site or the account.
  static String newId([Random? random]) {
    final rng = random ?? Random.secure();
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    final out = StringBuffer();
    for (var i = 0; i < 22; i++) {
      out.write(alphabet[rng.nextInt(64)]);
    }
    return out.toString();
  }

  static bool isValidId(String id) => _idPattern.hasMatch(id);

  VaultEntry copyWith({
    String? origin,
    String? username,
    String? password,
    String? note,
    int? updatedAt,
    int? usedAt,
    bool clearUsedAt = false,
  }) {
    return VaultEntry(
      id: id,
      type: type,
      origin: origin ?? this.origin,
      username: username ?? this.username,
      password: password ?? this.password,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      usedAt: clearUsedAt ? null : (usedAt ?? this.usedAt),
      deleted: deleted,
    );
  }

  /// The tombstone of this record: same id, no secrets, newer timestamp.
  VaultEntry asTombstone(int nowMs) {
    return VaultEntry(
      id: id,
      type: type,
      origin: origin,
      createdAt: createdAt,
      updatedAt: nowMs <= updatedAt ? updatedAt + 1 : nowMs,
      deleted: true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'v': 1,
    't': type == EntryType.login ? 'login' : 'never',
    'o': origin,
    if (username.isNotEmpty) 'u': username,
    if (password.isNotEmpty) 'p': password,
    if (note.isNotEmpty) 'n': note,
    'c': createdAt,
    'm': updatedAt,
    if (usedAt != null) 'l': usedAt,
    if (deleted) 'd': true,
  };

  /// Strictly validated: anything malformed (a hostile or corrupt record)
  /// yields `null` and is dropped, never half-trusted.
  static VaultEntry? tryFromJson(String id, Object? raw) {
    if (!isValidId(id) || raw is! Map) return null;
    final type = switch (raw['t']) {
      'login' => EntryType.login,
      'never' => EntryType.never,
      _ => null,
    };
    if (type == null) return null;
    final origin = raw['o'];
    if (origin is! String || origin.length > PasswordOrigin.maxLength) {
      return null;
    }
    // Re-normalise: a record can only ever apply to a real web origin.
    final normalised = PasswordOrigin.of(origin);
    if (normalised == null || normalised != origin) return null;
    String text(String key, int max) {
      final v = raw[key];
      if (v == null) return '';
      if (v is! String || v.length > max) throw const FormatException();
      return v;
    }

    final created = raw['c'];
    final updated = raw['m'];
    if (created is! int || updated is! int) return null;
    if (created < 0 || updated < 0) return null;
    final used = raw['l'];
    if (used != null && (used is! int || used < 0)) return null;
    final deleted = raw['d'] == true;
    try {
      final username = text('u', maxUsername);
      final password = text('p', maxPassword);
      final note = text('n', maxNote);
      if (deleted && (username.isNotEmpty || password.isNotEmpty)) return null;
      if (type == EntryType.login && !deleted && password.isEmpty) return null;
      return VaultEntry(
        id: id,
        type: type,
        origin: normalised,
        username: username,
        password: password,
        note: note,
        createdAt: created,
        updatedAt: updated,
        usedAt: used as int?,
        deleted: deleted,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() =>
      'VaultEntry($type, $origin, user: ${username.isEmpty ? '-' : '<redacted>'}, '
      'password: <redacted>${deleted ? ', deleted' : ''})';
}
