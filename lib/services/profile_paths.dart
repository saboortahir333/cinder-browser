import 'dart:io';
import 'dart:math';

/// Locations of the browser engine's on-disk profile (cookies, cache, site
/// storage). WebView2 cannot run without one, so this is the one piece of
/// local state that is genuinely necessary; everything user-owned (history,
/// bookmarks, tabs, settings) is memory + encrypted cloud only.
///
///  * default profile   -> the WebView2 plugin's default folder
///  * named profile     -> %LOCALAPPDATA%\Cinder\Profiles\<id>\WebView2
///  * private window    -> a random temp folder deleted on exit
class ProfilePaths {
  ProfilePaths._();

  static final RegExp privateDirPattern = RegExp(r'^cinder-private-[a-f0-9]{16}$');
  static final RegExp profileIdPattern = RegExp(r'^[a-z0-9_-]{1,32}$');

  /// Creates a unique private directory name. 64 bits of randomness makes
  /// the path unguessable by other local users/processes.
  static String newPrivateDirName([Random? random]) {
    final rng = random ?? Random.secure();
    final hex = List.generate(
      16,
      (_) => rng.nextInt(16).toRadixString(16),
    ).join();
    return 'cinder-private-$hex';
  }

  /// Folder for a named profile, or null for the default profile.
  /// [localAppData] is `%LOCALAPPDATA%`.
  static String? namedProfileDir(String profileId, String localAppData) {
    if (profileId == 'default') return null;
    if (!profileIdPattern.hasMatch(profileId)) return null;
    final sep = Platform.pathSeparator;
    return '$localAppData${sep}Cinder${sep}Profiles$sep$profileId${sep}WebView2';
  }

  static final RegExp _exeStemPattern = RegExp(r'^[A-Za-z0-9._ -]{1,100}$');

  /// The program's file name without folder or `.exe`, as the WebView2 plugin
  /// uses it to name the default profile's folder.
  static String exeStemOf(String resolvedExecutable) {
    final name = resolvedExecutable.split(RegExp(r'[\\/]')).last;
    return name.toLowerCase().endsWith('.exe')
        ? name.substring(0, name.length - 4)
        : name;
  }

  /// The folder the engine keeps cookies and site data in for [profileId]:
  /// a named profile's own folder, or the plugin's default folder
  /// (`%LOCALAPPDATA%\flutter_webview_windows\<program>`). Null when it cannot
  /// be worked out safely.
  static String? engineDataDir({
    required String profileId,
    required String localAppData,
    required String exeStem,
  }) {
    if (profileId != 'default') return namedProfileDir(profileId, localAppData);
    if (!_exeStemPattern.hasMatch(exeStem) || exeStem == '.' || exeStem == '..') {
      return null;
    }
    final sep = Platform.pathSeparator;
    return '$localAppData${sep}flutter_webview_windows$sep$exeStem';
  }

  /// True when [path] is exactly one of the two engine folders Cinder uses
  /// under [localAppData] and nothing else, so a bad path can never be deleted.
  static bool isEngineDataDir(String path, String localAppData) {
    String norm(String s) {
      var v = s.replaceAll('/', '\\');
      while (v.endsWith('\\')) {
        v = v.substring(0, v.length - 1);
      }
      return v.toLowerCase();
    }

    final root = norm(localAppData);
    final p = norm(path);
    if (root.isEmpty || !p.startsWith('$root\\')) return false;
    final parts = p.substring(root.length + 1).split('\\');
    if (parts.length == 2 && parts[0] == 'flutter_webview_windows') {
      return parts[1] != '.' && parts[1] != '..' && _exeStemPattern.hasMatch(parts[1]);
    }
    if (parts.length == 4 &&
        parts[0] == 'cinder' &&
        parts[1] == 'profiles' &&
        parts[3] == 'webview2') {
      return profileIdPattern.hasMatch(parts[2]);
    }
    return false;
  }

  /// Deletes the engine's data folder (cookies, cache, site storage) after the
  /// engine has let go of it. Only the exact folders [isEngineDataDir] accepts,
  /// and never through a link. Retries briefly because the engine's own
  /// processes release their files a moment after the last web view closes.
  /// Returns true when the folder is gone.
  static Future<bool> deleteEngineDataDir(
    String path,
    String localAppData, {
    int attempts = 8,
    Duration wait = const Duration(milliseconds: 400),
  }) async {
    if (!isEngineDataDir(path, localAppData)) return false;
    for (var i = 0; i < attempts; i++) {
      try {
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type == FileSystemEntityType.notFound) return true;
        if (type != FileSystemEntityType.directory) return false;
        await Directory(path).delete(recursive: true);
        return true;
      } catch (_) {
        if (i < attempts - 1) await Future<void>.delayed(wait);
      }
    }
    return FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.notFound;
  }

  /// Deletes [path] only if it is a real (non-link) directory directly inside
  /// [tempRoot] whose name matches the private-dir pattern. Anything else is
  /// ignored, so a bad path can never delete user data.
  static Future<bool> deletePrivateDir(String path, String tempRoot) async {
    try {
      final dir = Directory(path);
      final parent = dir.parent.path.toLowerCase().replaceAll('/', '\\');
      final expected = tempRoot.toLowerCase().replaceAll('/', '\\');
      final trimmed = expected.endsWith('\\')
          ? expected.substring(0, expected.length - 1)
          : expected;
      final actualParent = parent.endsWith('\\')
          ? parent.substring(0, parent.length - 1)
          : parent;
      final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (actualParent != trimmed || !privateDirPattern.hasMatch(name)) {
        return false;
      }
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
      await dir.delete(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static const String lockFileName = '.cinder.lock';

  /// A running private window keeps this exclusive lock for its lifetime so
  /// crash-cleanup never deletes a profile that is still in use.
  static RandomAccessFile? acquireLock(String dir) {
    try {
      final file = File('$dir${Platform.pathSeparator}$lockFileName');
      final handle = file.openSync(mode: FileMode.write);
      handle.lockSync(FileLock.exclusive);
      return handle;
    } catch (_) {
      return null;
    }
  }

  static bool _isLocked(Directory dir) {
    final file = File('${dir.path}${Platform.pathSeparator}$lockFileName');
    if (!file.existsSync()) return false;
    RandomAccessFile? handle;
    try {
      handle = file.openSync(mode: FileMode.append);
      handle.lockSync(FileLock.exclusive);
      return false;
    } catch (_) {
      return true;
    } finally {
      try {
        handle?.closeSync();
      } catch (_) {}
    }
  }

  /// Removes private folders left behind by a crash. Only folders older than
  /// [maxAge] are touched so another running private window is never hurt.
  static Future<int> sweepStalePrivateDirs(
    String tempRoot, {
    Duration maxAge = const Duration(days: 1),
    DateTime? now,
  }) async {
    var removed = 0;
    try {
      final cutoff = (now ?? DateTime.now()).subtract(maxAge);
      await for (final entity in Directory(tempRoot).list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (!privateDirPattern.hasMatch(name)) continue;
        final stat = await entity.stat();
        if (stat.modified.isAfter(cutoff)) continue;
        if (_isLocked(entity)) continue;
        if (await deletePrivateDir(entity.path, tempRoot)) removed++;
      }
    } catch (_) {}
    return removed;
  }
}
