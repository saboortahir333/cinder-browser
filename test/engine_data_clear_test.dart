import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/services/engine_data_policy.dart';
import 'package:saboor_browser/services/profile_paths.dart';

/// "Clear website logins when Cinder closes": which folder, how safely it is
/// deleted, and how the choice reaches the exit path. Uses only temp folders.
void main() {
  const local = r'C:\Users\someone\AppData\Local';

  group('which folder', () {
    test('program name is the file name without .exe', () {
      expect(ProfilePaths.exeStemOf(r'C:\Apps\Cinder\saboor_browser.exe'), 'saboor_browser');
      expect(ProfilePaths.exeStemOf('C:/Apps/Cinder/Cinder.EXE'), 'Cinder');
      expect(ProfilePaths.exeStemOf('cinder'), 'cinder');
    });

    test('default profile uses the plugin folder, named profiles their own', () {
      final sep = Platform.pathSeparator;
      expect(
        ProfilePaths.engineDataDir(profileId: 'default', localAppData: local, exeStem: 'saboor_browser'),
        '$local${sep}flutter_webview_windows${sep}saboor_browser',
      );
      expect(
        ProfilePaths.engineDataDir(profileId: 'work', localAppData: local, exeStem: 'x'),
        '$local${sep}Cinder${sep}Profiles${sep}work${sep}WebView2',
      );
    });

    test('an odd program name or profile id gives no folder', () {
      expect(ProfilePaths.engineDataDir(profileId: 'default', localAppData: local, exeStem: '..'), isNull);
      expect(ProfilePaths.engineDataDir(profileId: 'default', localAppData: local, exeStem: r'a\b'), isNull);
      expect(ProfilePaths.engineDataDir(profileId: 'default', localAppData: local, exeStem: ''), isNull);
      expect(ProfilePaths.engineDataDir(profileId: '../evil', localAppData: local, exeStem: 'x'), isNull);
    });
  });

  group('only the two engine folders may be deleted', () {
    test('accepts exactly the two shapes (any case, either slash)', () {
      expect(ProfilePaths.isEngineDataDir('$local\\flutter_webview_windows\\saboor_browser', local), isTrue);
      expect(ProfilePaths.isEngineDataDir('C:/Users/someone/AppData/Local/Cinder/Profiles/work/WebView2/', local), isTrue);
      expect(ProfilePaths.isEngineDataDir(r'c:\users\SOMEONE\appdata\local\cinder\profiles\work\webview2', local), isTrue);
    });

    test('refuses everything else', () {
      for (final bad in [
        local,
        r'C:\Users\someone',
        '$local\\Cinder',
        '$local\\Cinder\\Profiles',
        '$local\\Cinder\\Profiles\\work',
        '$local\\Cinder\\Profiles\\work\\WebView2\\Default',
        '$local\\Cinder\\Profiles\\work\\vault',
        '$local\\Cinder\\Profiles\\BAD ID\\WebView2',
        '$local\\Cinder\\Profiles\\..\\WebView2',
        '$local\\Cinder\\vault',
        '$local\\flutter_webview_windows',
        '$local\\flutter_webview_windows\\a\\b',
        '$local\\flutter_webview_windows\\..',
        '$local\\Cinder\\filters',
        r'C:\Users\someone\AppData\Local2\flutter_webview_windows\x',
        r'D:\other\flutter_webview_windows\x',
        '',
      ]) {
        expect(ProfilePaths.isEngineDataDir(bad, local), isFalse, reason: bad);
      }
      expect(ProfilePaths.isEngineDataDir('x', ''), isFalse);
    });
  });

  group('deleting', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('cinder_engine_'));
    tearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('removes the default profile folder and everything inside it', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}flutter_webview_windows${Platform.pathSeparator}app')
        ..createSync(recursive: true);
      File('${dir.path}${Platform.pathSeparator}Cookies').writeAsStringSync('x');
      Directory('${dir.path}${Platform.pathSeparator}Default${Platform.pathSeparator}Cache').createSync(recursive: true);

      expect(await ProfilePaths.deleteEngineDataDir(dir.path, root.path), isTrue);
      expect(dir.existsSync(), isFalse);
      // The shared parent is left alone.
      expect(Directory('${root.path}${Platform.pathSeparator}flutter_webview_windows').existsSync(), isTrue);
    });

    test('removes a named profile\'s engine folder but not the rest of the profile', () async {
      final sep = Platform.pathSeparator;
      final profile = Directory('${root.path}${sep}Cinder${sep}Profiles${sep}work')..createSync(recursive: true);
      final engine = Directory('${profile.path}${sep}WebView2')..createSync();
      final other = File('${profile.path}${sep}keep.txt')..writeAsStringSync('x');

      expect(await ProfilePaths.deleteEngineDataDir(engine.path, root.path), isTrue);
      expect(engine.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    });

    test('refuses a folder that is not an engine folder, and leaves it', () async {
      final sep = Platform.pathSeparator;
      final vault = Directory('${root.path}${sep}Cinder${sep}vault')..createSync(recursive: true);
      File('${vault.path}${sep}passwords-default.cpv').writeAsStringSync('x');

      expect(await ProfilePaths.deleteEngineDataDir(vault.path, root.path), isFalse);
      expect(File('${vault.path}${sep}passwords-default.cpv').existsSync(), isTrue);
      expect(await ProfilePaths.deleteEngineDataDir(root.path, root.path), isFalse);
      expect(root.existsSync(), isTrue);
    });

    test('a folder that is already gone counts as cleared', () async {
      final path = '${root.path}${Platform.pathSeparator}flutter_webview_windows${Platform.pathSeparator}none';
      expect(await ProfilePaths.deleteEngineDataDir(path, root.path), isTrue);
    });

    test('a file where the folder should be is not deleted', () async {
      final sep = Platform.pathSeparator;
      Directory('${root.path}${sep}flutter_webview_windows').createSync(recursive: true);
      final file = File('${root.path}${sep}flutter_webview_windows${sep}app')..writeAsStringSync('x');
      expect(await ProfilePaths.deleteEngineDataDir(file.path, root.path), isFalse);
      expect(file.existsSync(), isTrue);
    });
  });

  group('the choice', () {
    test('is off by default and notifies only on a change', () {
      final policy = EngineDataPolicy();
      var n = 0;
      policy.addListener(() => n++);
      expect(policy.clearOnExit, isFalse);
      policy.set(false);
      expect(n, 0);
      policy.set(true);
      expect(policy.clearOnExit, isTrue);
      expect(n, 1);
    });

    test('main.dart clears on exit only after the web views are gone, never for private windows', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('AppLifecycleListener(onExitRequested: _onExitRequested)'));
      expect(main, contains('kClearEngineDataPref'));
      final start = main.indexOf('Future<AppExitResponse> _onExitRequested()');
      expect(start, greaterThan(0));
      final body = main.substring(start, main.indexOf('void dispose()', start));
      expect(body, contains('_isPrivate'));
      expect(body, contains('AppExitResponse.exit'));
      expect(body, isNot(contains('AppExitResponse.cancel')));
      expect(body.indexOf('tab.dispose()'), lessThan(body.indexOf('deleteEngineDataDir')));
      expect(body.indexOf('flush()'), lessThan(body.indexOf('deleteEngineDataDir')));
    });

    test('the account dialog saves the choice to the encrypted preferences', () {
      final dialog = File('lib/ui/account_dialog.dart').readAsStringSync();
      expect(dialog, contains('setBool(kClearEngineDataPref'));
    });
  });
}
