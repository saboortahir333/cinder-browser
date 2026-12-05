import 'dart:io';

import 'package:saboor_browser/browser/session_model.dart' show TabSnapshot;
import 'package:saboor_browser/services/profile_paths.dart';

/// One profile as the switcher shows it.
class ProfileEntry {
  const ProfileEntry({required this.id, required this.name, this.isCurrent = false});

  /// `[a-z0-9_-]{1,32}`, or `default`. Also the folder name on disk.
  final String id;
  final String name;

  /// The profile this window is running in.
  final bool isCurrent;

  bool get isDefault => id == ProfileRegistry.defaultId;
}

/// Which profiles exist, and how new ones are named.
///
/// A profile's data folder is `%LOCALAPPDATA%\Cinder\Profiles\<id>`; the
/// default profile uses the engine's own folder instead. Names live in the
/// encrypted cloud store, but that store is per profile, so a window can only
/// read the names its own profile created. To still list every profile (and
/// to list profiles of a guest, whose records are never saved), the folders on
/// disk are read too, and a profile known only by its folder is shown with a
/// name made from its id.
class ProfileRegistry {
  ProfileRegistry._();

  static const String defaultId = 'default';
  static const int maxNameLength = 24;

  /// Stops a folder full of junk from making the list huge.
  static const int maxProfiles = 50;

  /// "my-work_2" -> "My Work 2". The name shown for a profile whose real name
  /// this window cannot read.
  static String displayNameFromId(String id) {
    if (id == defaultId) return 'Default';
    final words = id.split(RegExp(r'[-_]+')).where((w) => w.isNotEmpty);
    final out = [
      for (final w in words) '${w[0].toUpperCase()}${w.substring(1)}',
    ].join(' ');
    return out.isEmpty ? 'Profile' : out;
  }

  /// A name without control or direction-changing characters and with runs of
  /// spaces collapsed.
  static String cleanName(String raw) {
    // Line breaks and tabs become spaces first: the sanitizer would otherwise
    // delete them and glue the words on either side together.
    final spaced = raw.replaceAll(RegExp(r'\s+'), ' ');
    return TabSnapshot.sanitizeTitle(spaced).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Null when [raw] is fine as the name of a new profile, else what to tell
  /// the user. [existingNames] are compared ignoring case.
  static String? validateName(String raw, {Iterable<String> existingNames = const []}) {
    final name = cleanName(raw);
    if (name.isEmpty) return 'Give the profile a name.';
    if (name.runes.length > maxNameLength) {
      return 'Use $maxNameLength characters or fewer.';
    }
    final lower = name.toLowerCase();
    if (existingNames.any((n) => n.toLowerCase() == lower)) {
      return 'You already have a profile called “$name”.';
    }
    return null;
  }

  /// A valid, unused folder name for a profile called [name].
  ///
  /// Based on the name ("Work stuff" -> `work-stuff`); when that is taken, is
  /// `default`, or the name has no usable letters (all-Urdu, say) a short
  /// [suffix] is added. [taken] is compared ignoring case, because the folders
  /// live on a case-insensitive file system.
  static String idFor(
    String name,
    Iterable<String> taken, {
    required String Function() suffix,
  }) {
    final used = {for (final t in taken) t.toLowerCase()};
    var base = cleanName(name)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'profile';
    if (base.length > 24) base = base.substring(0, 24).replaceAll(RegExp(r'-+$'), '');
    if (base.isEmpty) base = 'profile';

    bool ok(String id) =>
        id != defaultId && !used.contains(id) && ProfilePaths.profileIdPattern.hasMatch(id);

    if (ok(base)) return base;
    for (var i = 0; i < 8; i++) {
      final s = suffix().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (s.isEmpty) continue;
      final id = '$base-${s.length > 7 ? s.substring(0, 7) : s}';
      if (ok(id)) return id;
    }
    // The suffix source kept colliding or gave nothing usable.
    return 'profile-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
  }

  /// Folder names under `<localAppData>\Cinder\Profiles` that are valid
  /// profile ids. Links are not followed, files are ignored, and any error
  /// gives an empty set: the list then simply has fewer profiles.
  static Set<String> listOnDisk(String? localAppData) {
    if (localAppData == null || localAppData.isEmpty) return {};
    final out = <String>{};
    try {
      final sep = Platform.pathSeparator;
      final root = Directory('$localAppData${sep}Cinder${sep}Profiles');
      if (!root.existsSync()) return out;
      for (final entity in root.listSync(followLinks: false)) {
        if (entity is! Directory) continue;
        final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
        if (segments.isEmpty) continue;
        final name = segments.last;
        if (name != defaultId && ProfilePaths.profileIdPattern.hasMatch(name)) {
          out.add(name);
          if (out.length >= maxProfiles) break;
        }
      }
    } catch (_) {}
    return out;
  }

  /// Every profile, `Default` first and the rest by name, from the cloud
  /// `profile` [records] (`{id, name}`), the folders on disk and the profile
  /// this window runs in. A record with a bad id or name is skipped.
  static List<ProfileEntry> merge({
    required String currentId,
    Iterable<Map<String, dynamic>> records = const [],
    Iterable<String> diskIds = const [],
  }) {
    bool valid(Object? id) =>
        id is String && id != defaultId && ProfilePaths.profileIdPattern.hasMatch(id);

    final names = <String, String>{};
    for (final r in records) {
      final id = r['id'];
      final name = r['name'];
      if (!valid(id) || name is! String) continue;
      final clean = cleanName(name);
      if (clean.isNotEmpty) names[id as String] = clean;
    }
    final ids = <String>{...names.keys};
    for (final d in diskIds) {
      if (valid(d)) ids.add(d);
    }
    if (valid(currentId)) ids.add(currentId);

    String nameOf(String id) => names[id] ?? displayNameFromId(id);
    final others = ids.toList()
      ..sort((a, b) {
        final byName = nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase());
        return byName != 0 ? byName : a.compareTo(b);
      });

    return [
      ProfileEntry(id: defaultId, name: 'Default', isCurrent: currentId == defaultId),
      for (final id in others)
        ProfileEntry(id: id, name: nameOf(id), isCurrent: id == currentId),
    ];
  }
}
