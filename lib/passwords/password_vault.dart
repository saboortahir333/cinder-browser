import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';
import 'package:saboor_browser/security/secure_storage.dart';

enum SaveOutcome { created, updated, unchanged, rejected, full }

/// One login read from an import file, before it becomes a [VaultEntry].
class ImportedLogin {
  const ImportedLogin({
    required this.origin,
    required this.username,
    required this.password,
    this.note = '',
  });

  final String origin;
  final String username;
  final String password;
  final String note;

  @override
  String toString() => 'ImportedLogin($origin, password: <redacted>)';
}

class ImportReport {
  const ImportReport({
    this.added = 0,
    this.replaced = 0,
    this.duplicates = 0,
    this.conflicts = 0,
    this.overLimit = 0,
  });

  /// New logins stored.
  final int added;

  /// Existing logins whose password was replaced by the imported one.
  final int replaced;

  /// Already saved with the same password: nothing to do.
  final int duplicates;

  /// Already saved with a *different* password and kept as it was.
  final int conflicts;

  /// Not stored because the vault is full.
  final int overLimit;
}

/// The local, encrypted store of saved logins.
///
/// * Everything is held in memory and mirrored to ONE file,
///   `%LOCALAPPDATA%\Cinder\vault\passwords-<profile>.cpv`, sealed with
///   AES-256-GCM. The file key is 256 random bits kept in the Windows secret
///   store (DPAPI), never next to the file, so the file alone (a backup, a
///   copy to a USB stick, another Windows account) opens nothing.
/// * The profile id is bound to the ciphertext as associated data, so a vault
///   file cannot be moved onto another profile unnoticed.
/// * It works for guests and offline. When the user is signed in with an
///   unlocked sync vault, [PasswordSync] mirrors the same records to the
///   end-to-end encrypted cloud store.
/// * Fail closed: if the key store is unavailable the vault stays in memory
///   and nothing is written; a file that cannot be decrypted is set aside,
///   never overwritten or trusted.
/// * Nothing here ever logs a user name, a password or a site.
class PasswordVault extends ChangeNotifier {
  PasswordVault._({
    required this.profileId,
    required this._file,
    required this._key,
    required this._saveDelay,
    required this._clock,
    this.loadProblem,
  });

  static const int maxLogins = 2000;
  static const int maxNeverSave = 500;
  static const int tombstoneDays = 180;
  static const int _isolateThreshold = 48 * 1024;
  static const List<int> _magic = [0x43, 0x50, 0x56, 0x31]; // "CPV1"
  static final RegExp _profilePattern = RegExp(r'^[a-z0-9_-]{1,32}$');

  final String profileId;
  final File? _file;
  final SecretKey? _key;
  final Duration _saveDelay;
  final int Function() _clock;

  /// Set when an existing vault file could not be read on this device.
  final String? loadProblem;

  final Map<String, VaultEntry> _entries = {};
  final Set<String> _dirty = {};
  String? _owner;
  bool _offerToSave = true;
  bool _disposed = false;
  Timer? _saveTimer;
  Future<void> _writeChain = Future.value();

  /// True when changes are written to disk.
  bool get isPersistent => _file != null && _key != null;

  /// A vault that never touches the disk (tests, and the fallback when the
  /// OS secret store is not available).
  factory PasswordVault.memory({
    String profileId = 'default',
    int Function()? clock,
  }) {
    return PasswordVault._(
      profileId: profileId,
      file: null,
      key: null,
      saveDelay: Duration.zero,
      clock: clock ?? _systemClock,
    );
  }

  static int _systemClock() => DateTime.now().toUtc().millisecondsSinceEpoch;

  static String? defaultDirectory() {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return null;
    final sep = Platform.pathSeparator;
    return '$local${sep}Cinder${sep}vault';
  }

  static String secretKeyName(String profileId) =>
      'cinder.pwvault.key.$profileId';

  /// Opens (or creates) the vault of [profileId].
  static Future<PasswordVault> open({
    required SecretStore secrets,
    required String profileId,
    String? directory,
    Duration saveDelay = const Duration(milliseconds: 400),
    int Function()? clock,
  }) async {
    if (!_profilePattern.hasMatch(profileId)) {
      throw ArgumentError('Invalid profile id');
    }
    final clockFn = clock ?? _systemClock;
    final dir = directory ?? defaultDirectory();
    if (dir == null) {
      return PasswordVault.memory(profileId: profileId, clock: clockFn);
    }
    final file = File('$dir${Platform.pathSeparator}passwords-$profileId.cpv');
    final keyName = secretKeyName(profileId);

    // 1. The file key (created on first use, verified by reading it back).
    Uint8List? keyBytes = _decodeKey(await secrets.read(keyName));
    var createdKey = false;
    if (keyBytes == null) {
      final fresh = _randomBytes(32);
      await secrets.write(keyName, base64Encode(fresh));
      final back = _decodeKey(await secrets.read(keyName));
      if (back == null || !_constantTimeEquals(back, fresh)) {
        // No durable secret store: keep the vault in memory only.
        return PasswordVault.memory(profileId: profileId, clock: clockFn);
      }
      keyBytes = fresh;
      createdKey = true;
    }
    final key = SecretKey(keyBytes);

    // 2. The vault file, if there is one.
    String? problem;
    Map<String, dynamic>? payload;
    try {
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        final clear = await _open(bytes, key, profileId);
        if (clear == null) {
          problem = createdKey
              ? 'The saved passwords on this device could not be unlocked (their key is gone).'
              : 'The saved passwords file on this device is damaged.';
          await _setAside(file);
        } else {
          final decoded = jsonDecode(utf8.decode(clear));
          if (decoded is Map<String, dynamic> && decoded['v'] == 1) {
            payload = decoded;
          } else {
            problem = 'The saved passwords file has an unknown format.';
            await _setAside(file);
          }
        }
      }
    } catch (_) {
      problem = 'The saved passwords file could not be read.';
      try {
        await _setAside(file);
      } catch (_) {}
    }

    final vault = PasswordVault._(
      profileId: profileId,
      file: file,
      key: key,
      saveDelay: saveDelay,
      clock: clockFn,
      loadProblem: problem,
    );
    if (payload != null) vault._load(payload);
    return vault;
  }

  // -- reading --------------------------------------------------------------

  /// Live logins ordered by site, then user name.
  List<VaultEntry> get logins {
    final list = _entries.values.where((e) => e.isLiveLogin).toList()
      ..sort((a, b) {
        final c = PasswordOrigin.label(a.origin).compareTo(
          PasswordOrigin.label(b.origin),
        );
        return c != 0
            ? c
            : a.username.toLowerCase().compareTo(b.username.toLowerCase());
      });
    return list;
  }

  int get loginCount => _entries.values.where((e) => e.isLiveLogin).length;

  /// Sites the user said never to offer to save passwords for.
  List<VaultEntry> get neverSaveSites =>
      _entries.values.where((e) => e.isLiveNever).toList()
        ..sort((a, b) => a.origin.compareTo(b.origin));

  VaultEntry? byId(String id) => _entries[id];

  /// Logins that may be offered on [pageUrl], best first: most recently used,
  /// then most recently changed.
  List<VaultEntry> loginsForPage(String pageUrl) {
    final origin = PasswordOrigin.of(pageUrl);
    if (origin == null) return const [];
    final list = _entries.values
        .where((e) => e.isLiveLogin && PasswordOrigin.matches(e.origin, origin))
        .toList()
      ..sort((a, b) {
        final used = (b.usedAt ?? 0).compareTo(a.usedAt ?? 0);
        if (used != 0) return used;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    return list;
  }

  /// The saved login of the same site and user name (case-insensitive, since
  /// most sites treat e-mail addresses that way), if any.
  VaultEntry? findLogin(String origin, String username) {
    final u = username.toLowerCase();
    for (final e in _entries.values) {
      if (e.isLiveLogin &&
          PasswordOrigin.sameSite(e.origin, origin) &&
          e.username.toLowerCase() == u) {
        return e;
      }
    }
    return null;
  }

  bool isNeverSaved(String origin) {
    for (final e in _entries.values) {
      if (e.isLiveNever && PasswordOrigin.sameSite(e.origin, origin)) {
        return true;
      }
    }
    return false;
  }

  /// Case-insensitive match on site, user name and note.
  static bool matchesQuery(VaultEntry e, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return PasswordOrigin.hostOf(e.origin).toLowerCase().contains(q) ||
        e.username.toLowerCase().contains(q) ||
        e.note.toLowerCase().contains(q);
  }

  /// Logins that share a password with another login (for the "reused" badge).
  Set<String> get reusedPasswordIds {
    final byPassword = <String, List<String>>{};
    for (final e in _entries.values) {
      if (e.isLiveLogin) {
        byPassword.putIfAbsent(e.password, () => []).add(e.id);
      }
    }
    return {
      for (final ids in byPassword.values)
        if (ids.length > 1) ...ids,
    };
  }

  bool get offerToSave => _offerToSave;
  set offerToSave(bool value) {
    if (_offerToSave == value) return;
    _offerToSave = value;
    _changed();
  }

  // -- writing --------------------------------------------------------------

  /// Creates a login, or updates the one with the same site and user name.
  ({SaveOutcome outcome, VaultEntry? entry}) save({
    required String origin,
    required String username,
    required String password,
    String note = '',
  }) {
    final normalised = PasswordOrigin.of(origin);
    if (normalised == null ||
        password.isEmpty ||
        password.length > VaultEntry.maxPassword ||
        username.length > VaultEntry.maxUsername ||
        note.length > VaultEntry.maxNote) {
      return (outcome: SaveOutcome.rejected, entry: null);
    }
    final existing = findLogin(normalised, username);
    final now = _clock();
    if (existing != null) {
      if (existing.password == password && existing.note == note) {
        return (outcome: SaveOutcome.unchanged, entry: existing);
      }
      final next = existing.copyWith(
        password: password,
        note: note,
        updatedAt: _after(existing.updatedAt, now),
      );
      _put(next);
      return (outcome: SaveOutcome.updated, entry: next);
    }
    if (loginCount >= maxLogins) {
      return (outcome: SaveOutcome.full, entry: null);
    }
    final entry = VaultEntry(
      id: VaultEntry.newId(),
      type: EntryType.login,
      origin: normalised,
      username: username,
      password: password,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
    _put(entry);
    return (outcome: SaveOutcome.created, entry: entry);
  }

  /// Edits a login. Returns the new record, `null` when it does not exist or
  /// the change is invalid, or when the edit would collide with another login
  /// of the same site and user name.
  VaultEntry? update(
    String id, {
    String? origin,
    String? username,
    String? password,
    String? note,
  }) {
    final current = _entries[id];
    if (current == null || !current.isLiveLogin) return null;
    String? normalised;
    if (origin != null) {
      normalised = PasswordOrigin.of(origin);
      if (normalised == null) return null;
    }
    final newPassword = password ?? current.password;
    final newUser = username ?? current.username;
    final newNote = note ?? current.note;
    if (newPassword.isEmpty ||
        newPassword.length > VaultEntry.maxPassword ||
        newUser.length > VaultEntry.maxUsername ||
        newNote.length > VaultEntry.maxNote) {
      return null;
    }
    final site = normalised ?? current.origin;
    final clash = findLogin(site, newUser);
    if (clash != null && clash.id != id) return null;
    if (site == current.origin &&
        newUser == current.username &&
        newPassword == current.password &&
        newNote == current.note) {
      return current;
    }
    final next = current.copyWith(
      origin: site,
      username: newUser,
      password: newPassword,
      note: newNote,
      updatedAt: _after(current.updatedAt, _clock()),
    );
    _put(next);
    return next;
  }

  bool delete(String id) {
    final current = _entries[id];
    if (current == null || current.deleted) return false;
    _put(current.asTombstone(_clock()));
    return true;
  }

  /// Deletes every saved login (the "never save" list is kept).
  int deleteAllLogins() {
    final now = _clock();
    var n = 0;
    for (final e in _entries.values.toList()) {
      if (e.isLiveLogin) {
        _entries[e.id] = e.asTombstone(now);
        _markDirty(e.id);
        n++;
      }
    }
    if (n > 0) _changed();
    return n;
  }

  /// Remembers that a login was just used (orders suggestions). Not synced as
  /// a change of its own, so a quiet fill does not rewrite the cloud record.
  void markUsed(String id) {
    final e = _entries[id];
    if (e == null || !e.isLiveLogin) return;
    _entries[id] = e.copyWith(usedAt: _clock());
    _scheduleSave();
  }

  /// "Never for this site" on (true) or off (false).
  void setNeverSave(String origin, bool never) {
    final normalised = PasswordOrigin.of(origin);
    if (normalised == null) return;
    VaultEntry? existing;
    for (final e in _entries.values) {
      if (e.type == EntryType.never &&
          PasswordOrigin.sameSite(e.origin, normalised) &&
          !e.deleted) {
        existing = e;
      }
    }
    if (never) {
      if (existing != null) return;
      if (neverSaveSites.length >= maxNeverSave) return;
      final now = _clock();
      _put(
        VaultEntry(
          id: VaultEntry.newId(),
          type: EntryType.never,
          origin: normalised,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } else if (existing != null) {
      _put(existing.asTombstone(_clock()));
    }
  }

  /// Adds logins from an import file.
  ImportReport importLogins(
    Iterable<ImportedLogin> items, {
    bool replaceConflicts = false,
  }) {
    var added = 0, replaced = 0, duplicates = 0, conflicts = 0, over = 0;
    var changed = false;
    for (final item in items) {
      final origin = PasswordOrigin.of(item.origin);
      if (origin == null ||
          item.password.isEmpty ||
          item.password.length > VaultEntry.maxPassword ||
          item.username.length > VaultEntry.maxUsername) {
        continue;
      }
      final note = item.note.length > VaultEntry.maxNote
          ? item.note.substring(0, VaultEntry.maxNote)
          : item.note;
      final existing = findLogin(origin, item.username);
      final now = _clock();
      if (existing != null) {
        if (existing.password == item.password) {
          duplicates++;
        } else if (replaceConflicts) {
          _entries[existing.id] = existing.copyWith(
            password: item.password,
            note: note.isEmpty ? existing.note : note,
            updatedAt: _after(existing.updatedAt, now),
          );
          _markDirty(existing.id);
          replaced++;
          changed = true;
        } else {
          conflicts++;
        }
        continue;
      }
      if (loginCount >= maxLogins) {
        over++;
        continue;
      }
      final id = VaultEntry.newId();
      _entries[id] = VaultEntry(
        id: id,
        type: EntryType.login,
        origin: origin,
        username: item.username,
        password: item.password,
        note: note,
        createdAt: now,
        updatedAt: now,
      );
      _markDirty(id);
      added++;
      changed = true;
    }
    if (changed) _changed();
    return ImportReport(
      added: added,
      replaced: replaced,
      duplicates: duplicates,
      conflicts: conflicts,
      overLimit: over,
    );
  }

  /// What [importLogins] would do, without changing anything.
  ImportReport previewImport(
    Iterable<ImportedLogin> items, {
    bool replaceConflicts = false,
  }) {
    var added = 0, replaced = 0, duplicates = 0, conflicts = 0, over = 0;
    // Passwords by "site|user" as they would be after earlier rows of the file.
    final seen = <String, String>{};
    var count = loginCount;
    for (final item in items) {
      final origin = PasswordOrigin.of(item.origin);
      if (origin == null ||
          item.password.isEmpty ||
          item.password.length > VaultEntry.maxPassword ||
          item.username.length > VaultEntry.maxUsername) {
        continue;
      }
      final key = '${_siteKey(origin)}\u0000${item.username.toLowerCase()}';
      final known = seen[key] ?? findLogin(origin, item.username)?.password;
      if (known != null) {
        if (known == item.password) {
          duplicates++;
        } else if (replaceConflicts) {
          seen[key] = item.password;
          replaced++;
        } else {
          conflicts++;
        }
        continue;
      }
      if (count >= maxLogins) {
        over++;
        continue;
      }
      count++;
      seen[key] = item.password;
      added++;
    }
    return ImportReport(
      added: added,
      replaced: replaced,
      duplicates: duplicates,
      conflicts: conflicts,
      overLimit: over,
    );
  }

  // -- sync support ---------------------------------------------------------

  /// The account (user id) whose cloud the records are synced with, or `null`
  /// for records that only exist on this device.
  String? get owner => _owner;

  /// Every record including tombstones.
  List<VaultEntry> get allEntries => List.unmodifiable(_entries.values);

  /// Records changed on this device and not yet confirmed uploaded.
  Set<String> get dirtyIds => Set.unmodifiable(_dirty);

  /// Starts syncing with [userId]'s cloud: every local record is uploaded.
  void adoptOwner(String userId) {
    if (_owner == userId) return;
    _owner = userId;
    _dirty
      ..clear()
      ..addAll(_entries.keys);
    _changed();
  }

  /// Signing out. Synced records leave the device; records the cloud has not
  /// confirmed yet stay, as local-only records, so signing out never silently
  /// loses a password.
  void releaseOwner() {
    if (_owner == null) return;
    for (final id in _entries.keys.toList()) {
      if (!_dirty.contains(id)) _entries.remove(id);
    }
    _dirty.clear();
    _owner = null;
    _changed();
  }

  void markSynced(Iterable<String> ids) {
    final before = _dirty.length;
    _dirty.removeAll(ids);
    if (_dirty.length != before) _scheduleSave();
  }

  /// Merges the cloud copy into the vault: the newer record of each id wins,
  /// deletions (tombstones) included. Returns the local records the cloud
  /// does not have or has an older copy of, which the caller uploads.
  List<VaultEntry> mergeRemote(Iterable<VaultEntry> remote) {
    final now = _clock();
    final ceiling = now + const Duration(days: 1).inMilliseconds;
    final seen = <String>{};
    var changed = false;
    final push = <VaultEntry>[];
    for (final r in remote) {
      seen.add(r.id);
      // A skewed clock must not let one record win every future merge.
      final incoming = r.updatedAt > ceiling
          ? VaultEntry(
              id: r.id,
              type: r.type,
              origin: r.origin,
              username: r.username,
              password: r.password,
              note: r.note,
              createdAt: r.createdAt,
              updatedAt: now,
              usedAt: r.usedAt,
              deleted: r.deleted,
            )
          : r;
      final local = _entries[r.id];
      if (local == null) {
        _entries[r.id] = incoming;
        changed = true;
      } else if (incoming.updatedAt > local.updatedAt) {
        _entries[r.id] = incoming.usedAt == null && local.usedAt != null
            ? incoming.copyWith(usedAt: local.usedAt)
            : incoming;
        _dirty.remove(r.id);
        changed = true;
      } else if (incoming.updatedAt < local.updatedAt) {
        push.add(local);
      } else {
        _dirty.remove(r.id);
      }
    }
    for (final e in _entries.values) {
      if (!seen.contains(e.id)) push.add(e);
    }
    // Two devices that saved the same login independently end up with two
    // records: keep the newest, delete the other.
    final byKey = <String, VaultEntry>{};
    for (final e in _entries.values.toList()) {
      if (!e.isLiveLogin) continue;
      final key = '${_siteKey(e.origin)}\u0000${e.username.toLowerCase()}';
      final other = byKey[key];
      if (other == null) {
        byKey[key] = e;
        continue;
      }
      final keepNew =
          e.updatedAt > other.updatedAt ||
          (e.updatedAt == other.updatedAt && e.id.compareTo(other.id) < 0);
      final keep = keepNew ? e : other;
      final drop = keepNew ? other : e;
      byKey[key] = keep;
      final tomb = drop.asTombstone(now);
      _entries[drop.id] = tomb;
      _markDirty(drop.id);
      push.add(tomb);
      changed = true;
    }
    if (changed) _changed();
    final unique = <String, VaultEntry>{};
    for (final e in push) {
      unique[e.id] = _entries[e.id] ?? e;
    }
    return unique.values.toList();
  }

  static String _siteKey(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null) return origin;
    var host = uri.host;
    if (host.startsWith('www.')) host = host.substring(4);
    return '${uri.scheme}://$host:${uri.hasPort ? uri.port : ''}';
  }

  /// Drops tombstones older than [tombstoneDays]; returns their ids so the
  /// caller can remove them from the cloud as well.
  List<String> purgeTombstones() {
    final cutoff =
        _clock() - const Duration(days: tombstoneDays).inMilliseconds;
    final ids = <String>[
      for (final e in _entries.values)
        if (e.deleted && e.updatedAt < cutoff && !_dirty.contains(e.id)) e.id,
    ];
    if (ids.isEmpty) return ids;
    ids.forEach(_entries.remove);
    _scheduleSave();
    return ids;
  }

  // -- persistence ----------------------------------------------------------

  /// Writes pending changes now (app exit, tests).
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _enqueueWrite();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }

  void _put(VaultEntry e) {
    _entries[e.id] = e;
    _markDirty(e.id);
    _changed();
  }

  void _markDirty(String id) {
    if (_owner != null) _dirty.add(id);
  }

  void _changed() {
    _scheduleSave();
    if (!_disposed) notifyListeners();
  }

  int _after(int previous, int now) => now <= previous ? previous + 1 : now;

  void _scheduleSave() {
    if (!isPersistent || _disposed) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, () => unawaited(_enqueueWrite()));
  }

  Future<void> _enqueueWrite() {
    if (!isPersistent) return Future.value();
    // Serialise writes so two saves can never interleave their temp files.
    _writeChain = _writeChain.then((_) => _writeNow()).catchError((Object e) {
      debugPrint('PasswordVault write failed: ${e.runtimeType}');
    });
    return _writeChain;
  }

  Future<void> _writeNow() async {
    final file = _file!;
    final key = _key!;
    final payload = utf8.encode(
      jsonEncode(<String, dynamic>{
        'v': 1,
        'owner': _owner,
        'settings': {'offer': _offerToSave},
        'dirty': _dirty.toList(),
        'entries': {
          for (final e in _entries.entries) e.key: e.value.toJson(),
        },
      }),
    );
    final sealed = await _seal(Uint8List.fromList(payload), key, profileId);
    payload.fillRange(0, payload.length, 0);
    final dir = file.parent;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(sealed, flush: true);
    await temp.rename(file.path);
  }

  void _load(Map<String, dynamic> payload) {
    final owner = payload['owner'];
    if (owner is String && owner.isNotEmpty && owner.length <= 64) {
      _owner = owner;
    }
    final settings = payload['settings'];
    if (settings is Map && settings['offer'] is bool) {
      _offerToSave = settings['offer'] as bool;
    }
    final entries = payload['entries'];
    if (entries is Map) {
      for (final e in entries.entries) {
        final entry = VaultEntry.tryFromJson(e.key.toString(), e.value);
        if (entry != null) _entries[entry.id] = entry;
      }
    }
    final dirty = payload['dirty'];
    if (dirty is List && _owner != null) {
      for (final id in dirty) {
        if (id is String && _entries.containsKey(id)) _dirty.add(id);
      }
    }
  }

  // -- file sealing ---------------------------------------------------------

  static final AesGcm _aes = AesGcm.with256bits();

  static List<int> _aad(String profileId) =>
      utf8.encode('cinder|pwvault|v1|$profileId');

  static Future<Uint8List> _seal(
    Uint8List clear,
    SecretKey key,
    String profileId,
  ) async {
    Future<Uint8List> run() async {
      final box = await _aes.encrypt(
        clear,
        secretKey: key,
        aad: _aad(profileId),
      );
      final out = BytesBuilder(copy: false)
        ..add(_magic)
        ..add(box.nonce)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      return out.toBytes();
    }

    if (clear.length < _isolateThreshold) return run();
    final keyBytes = Uint8List.fromList(await key.extractBytes());
    return Isolate.run(() async {
      final box = await AesGcm.with256bits().encrypt(
        clear,
        secretKey: SecretKey(keyBytes),
        aad: _aad(profileId),
      );
      final out = BytesBuilder(copy: false)
        ..add(_magic)
        ..add(box.nonce)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      return out.toBytes();
    });
  }

  /// `null` for anything that is not a vault sealed with [key] for
  /// [profileId] (wrong key, tampering, truncation, another profile's file).
  static Future<Uint8List?> _open(
    Uint8List bytes,
    SecretKey key,
    String profileId,
  ) async {
    if (bytes.length < _magic.length + 12 + 16) return null;
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) return null;
    }
    final nonce = bytes.sublist(4, 16);
    final mac = bytes.sublist(bytes.length - 16);
    final cipher = bytes.sublist(16, bytes.length - 16);
    Future<Uint8List?> run() async {
      try {
        final clear = await _aes.decrypt(
          SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
          secretKey: key,
          aad: _aad(profileId),
        );
        return Uint8List.fromList(clear);
      } catch (_) {
        return null;
      }
    }

    if (bytes.length < _isolateThreshold) return run();
    final keyBytes = Uint8List.fromList(await key.extractBytes());
    return Isolate.run(() async {
      try {
        final clear = await AesGcm.with256bits().decrypt(
          SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
          secretKey: SecretKey(keyBytes),
          aad: _aad(profileId),
        );
        return Uint8List.fromList(clear);
      } catch (_) {
        return null;
      }
    });
  }

  /// Keeps an unreadable vault file (it may become readable again, e.g. when
  /// the Windows account is repaired) instead of overwriting it.
  static Future<void> _setAside(File file) async {
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    await file.rename('${file.path}.unreadable-$stamp');
    // Keep only the three newest set-aside copies.
    final dir = file.parent;
    final name = file.uri.pathSegments.last;
    final aside = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('$name.unreadable-'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in aside.skip(3)) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
  }

  static Uint8List? _decodeKey(String? raw) {
    if (raw == null) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
    } catch (_) {
      return null;
    }
  }

  static Uint8List _randomBytes(int n) {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rng.nextInt(256)));
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
