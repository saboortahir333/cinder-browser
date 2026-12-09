import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every menu goes through `showCinderMenu` / `CinderMenuButton`
/// (lib/ui/chrome/cinder_menu.dart) so they all look and behave alike. A
/// Material popup menu creeping back in would bring the old look with it.
void main() {
  test('lib/ contains no PopupMenuButton, PopupMenuItem, PopupMenuDivider or showMenu(', () {
    final forbidden = RegExp(r'PopupMenuButton|PopupMenuItem|PopupMenuDivider|\bshowMenu\s*[<(]');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.startsWith('lib/src/')) continue; // generated bridge code
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//')) continue; // comments may mention them
        if (forbidden.hasMatch(line)) offenders.add('$path:${i + 1}: ${line.trim()}');
      }
    }
    expect(offenders, isEmpty, reason: 'Use showCinderMenu/CinderMenuButton instead:\n${offenders.join('\n')}');
  });
}
