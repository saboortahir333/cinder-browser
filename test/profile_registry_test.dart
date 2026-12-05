import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/services/profile_paths.dart';
import 'package:saboor_browser/services/profile_registry.dart';

List<String> ids(List<ProfileEntry> l) => [for (final e in l) e.id];
List<String> names(List<ProfileEntry> l) => [for (final e in l) e.name];

void main() {
  group('displayNameFromId', () {
    test('turns an id into a readable name', () {
      expect(ProfileRegistry.displayNameFromId('work'), 'Work');
      expect(ProfileRegistry.displayNameFromId('my-work'), 'My Work');
      expect(ProfileRegistry.displayNameFromId('side_project-2'), 'Side Project 2');
      expect(ProfileRegistry.displayNameFromId('default'), 'Default');
    });

    test('never returns an empty name', () {
      expect(ProfileRegistry.displayNameFromId('-'), 'Profile');
      expect(ProfileRegistry.displayNameFromId('___'), 'Profile');
      expect(ProfileRegistry.displayNameFromId(''), 'Profile');
    });
  });

  group('validateName', () {
    test('accepts an ordinary name', () {
      expect(ProfileRegistry.validateName('Work'), isNull);
      expect(ProfileRegistry.validateName('  Family  '), isNull);
      expect(ProfileRegistry.validateName('اردو'), isNull);
    });

    test('rejects an empty, blank or invisible-only name', () {
      expect(ProfileRegistry.validateName(''), isNotNull);
      expect(ProfileRegistry.validateName('    '), isNotNull);
      expect(ProfileRegistry.validateName('\u200b\u200e\n\t'), isNotNull);
    });

    test('rejects a name over the limit, counting letters not bytes', () {
      expect(ProfileRegistry.validateName('x' * 24), isNull);
      expect(ProfileRegistry.validateName('x' * 25), contains('24'));
      expect(ProfileRegistry.validateName('خ' * 24), isNull);
      expect(ProfileRegistry.validateName('🔥' * 24), isNull);
      expect(ProfileRegistry.validateName('🔥' * 25), isNotNull);
    });

    test('rejects a name already in use, ignoring case and spacing', () {
      expect(
        ProfileRegistry.validateName('work', existingNames: ['Work']),
        contains('already'),
      );
      expect(
        ProfileRegistry.validateName('  WORK ', existingNames: ['Work']),
        isNotNull,
      );
      expect(ProfileRegistry.validateName('Default', existingNames: ['Default']), isNotNull);
      expect(ProfileRegistry.validateName('Work 2', existingNames: ['Work']), isNull);
    });

    test('the message names the profile the user typed, cleaned', () {
      expect(
        ProfileRegistry.validateName('  Work   stuff ', existingNames: ['work stuff']),
        contains('“Work stuff”'),
      );
    });
  });

  group('cleanName', () {
    test('drops control and direction characters and collapses spaces', () {
      expect(ProfileRegistry.cleanName('  A \u202e B\u0000  C '), 'A B C');
      expect(ProfileRegistry.cleanName('Work\n\tHome'), 'Work Home');
    });
  });

  group('idFor', () {
    String sfx() => 'a1b2c';

    test('is the name in lower case with dashes', () {
      expect(ProfileRegistry.idFor('Work', [], suffix: sfx), 'work');
      expect(ProfileRegistry.idFor('My Side Project!', [], suffix: sfx), 'my-side-project');
      expect(ProfileRegistry.idFor('  --Hi--  ', [], suffix: sfx), 'hi');
    });

    test('is always a valid id', () {
      for (final n in [
        'Work',
        'a',
        'A/B\\C',
        '../../etc',
        'C:\\Windows',
        'x' * 24,
        'ÅÄÖ 1',
        '🔥',
        'اردو',
        ' ',
      ]) {
        final id = ProfileRegistry.idFor(n, [], suffix: sfx);
        expect(ProfilePaths.profileIdPattern.hasMatch(id), isTrue, reason: '"$n" -> "$id"');
        expect(id, isNot('default'));
      }
    });

    test('cannot be used to leave the profiles folder', () {
      final id = ProfileRegistry.idFor('../../Windows/System32', [], suffix: sfx);
      expect(id.contains('.'), isFalse);
      expect(id.contains('/'), isFalse);
      expect(id.contains('\\'), isFalse);
    });

    test('a name with no usable letters still gets an id', () {
      expect(ProfileRegistry.idFor('اردو', [], suffix: sfx), 'profile');
      expect(ProfileRegistry.idFor('🔥🔥', ['profile'], suffix: sfx), 'profile-a1b2c');
    });

    test('adds a suffix when the id is taken, ignoring case', () {
      expect(ProfileRegistry.idFor('Work', ['work'], suffix: sfx), 'work-a1b2c');
      expect(ProfileRegistry.idFor('Work', ['WORK'], suffix: sfx), 'work-a1b2c');
    });

    test('never returns default', () {
      expect(ProfileRegistry.idFor('Default', [], suffix: sfx), 'default-a1b2c');
      expect(ProfileRegistry.idFor('default', [], suffix: sfx), isNot('default'));
    });

    test('fits the length limit with a suffix', () {
      final id = ProfileRegistry.idFor('x' * 24, ['x' * 24], suffix: () => 'abcdefghijk');
      expect(id.length <= 32, isTrue);
      expect(ProfilePaths.profileIdPattern.hasMatch(id), isTrue);
    });

    test('a long name is cut without a trailing dash', () {
      final id = ProfileRegistry.idFor('${'a' * 23} bbbbbb', [], suffix: sfx);
      expect(id.endsWith('-'), isFalse);
      expect(id.length <= 24, isTrue);
    });

    test('tries a new suffix when the first collides', () {
      var n = 0;
      final id = ProfileRegistry.idFor(
        'Work',
        ['work', 'work-aaaa', 'work-bbbb'],
        suffix: () => ['aaaa', 'bbbb', 'cccc'][n++],
      );
      expect(id, 'work-cccc');
    });

    test('falls back to a unique id when the suffix is useless', () {
      final id = ProfileRegistry.idFor('Work', ['work'], suffix: () => '!!!');
      expect(ProfilePaths.profileIdPattern.hasMatch(id), isTrue);
      expect(id, startsWith('profile-'));
      final stuck = ProfileRegistry.idFor('Work', ['work', 'work-zz'], suffix: () => 'zz');
      expect(ProfilePaths.profileIdPattern.hasMatch(stuck), isTrue);
      expect(['work', 'work-zz'].contains(stuck), isFalse);
    });

    test('a long suffix is shortened', () {
      final id = ProfileRegistry.idFor('Work', ['work'], suffix: () => 'abcdefghijklmnop');
      expect(id, 'work-abcdefg');
    });
  });

  group('merge', () {
    test('always lists Default first, even with nothing else', () {
      final l = ProfileRegistry.merge(currentId: 'default');
      expect(ids(l), ['default']);
      expect(l.single.isCurrent, isTrue);
      expect(l.single.isDefault, isTrue);
      expect(l.single.name, 'Default');
    });

    test('lists the others by name, ignoring case', () {
      final l = ProfileRegistry.merge(
        currentId: 'default',
        records: [
          {'id': 'zed', 'name': 'Zed'},
          {'id': 'work', 'name': 'work'},
          {'id': 'alpha', 'name': 'Beta'},
        ],
      );
      expect(names(l), ['Default', 'Beta', 'work', 'Zed']);
    });

    test('shows profiles that exist only on disk, named from their id', () {
      final l = ProfileRegistry.merge(currentId: 'default', diskIds: ['side-project']);
      expect(ids(l), ['default', 'side-project']);
      expect(names(l), ['Default', 'Side Project']);
    });

    test('a saved name wins over the name made from the id', () {
      final l = ProfileRegistry.merge(
        currentId: 'default',
        records: [
          {'id': 'work', 'name': 'Work & Co'},
        ],
        diskIds: ['work'],
      );
      expect(names(l), ['Default', 'Work & Co']);
    });

    test('a profile in two sources is listed once', () {
      final l = ProfileRegistry.merge(
        currentId: 'work',
        records: [
          {'id': 'work', 'name': 'Work'},
          {'id': 'work', 'name': 'Work again'},
        ],
        diskIds: ['work', 'work'],
      );
      expect(ids(l).where((i) => i == 'work'), hasLength(1));
    });

    test('marks only the profile this window runs in', () {
      final l = ProfileRegistry.merge(
        currentId: 'work',
        records: [
          {'id': 'work', 'name': 'Work'},
          {'id': 'home', 'name': 'Home'},
        ],
      );
      expect(l.where((e) => e.isCurrent).map((e) => e.id), ['work']);
    });

    test('lists the current profile even when no record or folder shows it', () {
      final l = ProfileRegistry.merge(currentId: 'made-by-hand');
      expect(ids(l), ['default', 'made-by-hand']);
      expect(l.last.isCurrent, isTrue);
    });

    test('skips records with a bad id, a bad name or the default id', () {
      final l = ProfileRegistry.merge(
        currentId: 'default',
        records: [
          {'id': '../evil', 'name': 'Evil'},
          {'id': 'UPPER', 'name': 'Upper'},
          {'id': 'a b', 'name': 'Space'},
          {'id': '', 'name': 'Empty'},
          {'id': 'x' * 33, 'name': 'Long'},
          {'id': 'default', 'name': 'Fake default'},
          {'id': 'noname'},
          {'id': 'badname', 'name': 42},
          {'id': 'blank', 'name': '   '},
          {'id': 7, 'name': 'Number'},
          {'id': null, 'name': 'Null'},
          {'id': 'good', 'name': 'Good'},
        ],
      );
      expect(ids(l), ['default', 'good']);
      expect(names(l), ['Default', 'Good']);
    });

    test('skips disk ids and a current id that are not valid', () {
      final l = ProfileRegistry.merge(
        currentId: '../x',
        diskIds: ['..', 'A', 'default', 'fine'],
      );
      expect(ids(l), ['default', 'fine']);
      expect(l.first.isCurrent, isFalse);
    });

    test('cleans names from records', () {
      final l = ProfileRegistry.merge(
        currentId: 'default',
        records: [
          {'id': 'work', 'name': '  Work \u202e  stuff\n'},
        ],
      );
      expect(names(l).last, 'Work stuff');
    });
  });

  group('listOnDisk', () {
    late Directory tmp;
    late String profiles;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('cinder-profiles-test-');
      profiles = '${tmp.path}${Platform.pathSeparator}Cinder${Platform.pathSeparator}Profiles';
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    void mk(String name) =>
        Directory('$profiles${Platform.pathSeparator}$name').createSync(recursive: true);

    test('finds profile folders', () {
      mk('work');
      mk('home-2');
      expect(ProfileRegistry.listOnDisk(tmp.path), {'work', 'home-2'});
    });

    test('is empty when there is no Profiles folder yet', () {
      expect(ProfileRegistry.listOnDisk(tmp.path), isEmpty);
    });

    test('is empty for a missing or empty base folder', () {
      expect(ProfileRegistry.listOnDisk(null), isEmpty);
      expect(ProfileRegistry.listOnDisk(''), isEmpty);
      expect(
        ProfileRegistry.listOnDisk('${tmp.path}${Platform.pathSeparator}nope'),
        isEmpty,
      );
    });

    test('ignores files, bad names and the default id', () {
      mk('work');
      mk('UPPER');
      mk('has space');
      mk('default');
      mk('.hidden');
      File('$profiles${Platform.pathSeparator}notes').writeAsStringSync('x');
      File('$profiles${Platform.pathSeparator}file-profile').writeAsStringSync('x');
      expect(ProfileRegistry.listOnDisk(tmp.path), {'work'});
    });

    test('stops at the limit', () {
      for (var i = 0; i < ProfileRegistry.maxProfiles + 10; i++) {
        mk('p$i');
      }
      expect(ProfileRegistry.listOnDisk(tmp.path).length, ProfileRegistry.maxProfiles);
    });

    test('matches how the app builds the folder path', () {
      mk('work');
      final dir = ProfilePaths.namedProfileDir('work', tmp.path)!;
      expect(dir.startsWith(profiles), isTrue);
      // A WebView2 folder inside is not mistaken for a profile.
      Directory(dir).createSync(recursive: true);
      expect(ProfileRegistry.listOnDisk(tmp.path), {'work'});
    });
  });
}
