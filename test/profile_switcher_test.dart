import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/services/profile_registry.dart';
import 'package:saboor_browser/ui/profiles/profile_switcher.dart';

List<ProfileEntry> sample({String current = 'default'}) => [
  ProfileEntry(id: 'default', name: 'Default', isCurrent: current == 'default'),
  ProfileEntry(id: 'home', name: 'Home', isCurrent: current == 'home'),
  ProfileEntry(id: 'work', name: 'Work', isCurrent: current == 'work'),
];

class _Harness {
  _Harness({List<ProfileEntry>? profiles}) : profiles = profiles ?? sample();

  List<ProfileEntry> profiles;
  final opened = <String>[];
  final created = <String>[];
  int dismissed = 0;

  /// What onOpen / onCreate answer with.
  String? openProblem;
  String? createProblem;
  Object? openThrows;
  Completer<void>? openGate;
  Completer<void>? createGate;

  Future<String?> onOpen(String id) async {
    opened.add(id);
    if (openGate != null) await openGate!.future;
    if (openThrows != null) throw openThrows!;
    return openProblem;
  }

  Future<String?> onCreate(String name) async {
    created.add(name);
    if (createGate != null) await createGate!.future;
    return createProblem;
  }

  Widget panel(BrowserPalette palette, {double textScale = 1}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
            child: ProfileSwitcherPanel(
              palette: palette,
              profiles: () => List.of(profiles),
              onOpen: onOpen,
              onCreate: onCreate,
              onClose: () => dismissed++,
            ),
          ),
        ),
      ),
    ),
  );

  Widget host(BrowserPalette palette) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showProfileSwitcher(
              context,
              palette: palette,
              profiles: () => List.of(profiles),
              onOpen: onOpen,
              onCreate: onCreate,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _show(
  WidgetTester tester,
  _Harness h, {
  BrowserPalette? palette,
  Size size = const Size(1100, 800),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(h.panel(palette ?? kPalettes[1], textScale: textScale));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

Future<void> _create(WidgetTester tester) async {
  await tester.tap(find.text('Create'));
  await tester.pump();
  await tester.pump();
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('the list', () {
    testWidgets('shows every profile and marks this window', (tester) async {
      final h = _Harness(profiles: sample(current: 'work'));
      await _show(tester, h);
      expect(find.text('Default'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Work'), findsOneWidget);
      expect(find.text('This window'), findsOneWidget);
      // The badge belongs to Work.
      final badge = tester.getCenter(find.text('This window'));
      final work = tester.getCenter(find.text('Work'));
      expect((badge.dy - work.dy).abs() < 4, isTrue);
    });

    testWidgets('each profile shows its first letter', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      expect(find.text('D'), findsOneWidget);
      expect(find.text('H'), findsOneWidget);
      expect(find.text('W'), findsOneWidget);
    });

    testWidgets('a name that starts with a lower-case or non-Latin letter gets a capital', (
      tester,
    ) async {
      final h = _Harness(
        profiles: const [
          ProfileEntry(id: 'default', name: 'Default', isCurrent: true),
          ProfileEntry(id: 'a', name: 'été'),
          ProfileEntry(id: 'b', name: 'اردو'),
          ProfileEntry(id: 'c', name: '🔥 hot'),
        ],
      );
      await _show(tester, h);
      expect(find.text('É'), findsOneWidget);
      expect(find.text('ا'), findsOneWidget);
      expect(find.text('🔥'), findsOneWidget);
    });

    testWidgets('explains what a profile is', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      expect(find.textContaining('own logins, cookies and settings'), findsOneWidget);
    });

    testWidgets('a long name is cut with an ellipsis, not overflowed', (tester) async {
      final h = _Harness(
        profiles: [
          const ProfileEntry(id: 'default', name: 'Default', isCurrent: true),
          ProfileEntry(id: 'long', name: 'A very long profile name ' * 6),
        ],
      );
      await _show(tester, h, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
    });
  });

  group('opening a profile', () {
    testWidgets('tapping a profile opens it and closes the switcher', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await tester.tap(find.text('Work'));
      await tester.pump();
      await tester.pump();
      expect(h.opened, ['work']);
      expect(h.dismissed, 1);
    });

    testWidgets('tapping this window does nothing', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await tester.tap(find.text('Default'));
      await tester.pump();
      expect(h.opened, isEmpty);
      expect(h.dismissed, 0);
    });

    testWidgets('a problem is shown, the switcher stays and can retry', (tester) async {
      final h = _Harness()..openProblem = 'Could not open a new window.';
      await _show(tester, h);
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Could not open a new window.'), findsOneWidget);
      expect(h.dismissed, 0);
      h.openProblem = null;
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.pump();
      expect(h.opened, ['home', 'home']);
      expect(h.dismissed, 1);
    });

    testWidgets('the problem goes away when you try again', (tester) async {
      final h = _Harness()..openProblem = 'Could not open a new window.';
      await _show(tester, h);
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.pump();
      h.openProblem = null;
      h.openGate = Completer<void>();
      await tester.tap(find.text('Home'));
      await tester.pump();
      expect(find.text('Could not open a new window.'), findsNothing);
      h.openGate!.complete();
      await tester.pump();
      await tester.pump();
    });

    testWidgets('a double click opens only one window', (tester) async {
      final h = _Harness()..openGate = Completer<void>();
      await _show(tester, h);
      await tester.tap(find.text('Work'));
      await tester.pump();
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.tap(find.text('Work'));
      await tester.pump();
      expect(h.opened, ['work'], reason: 'nothing else may start while one is opening');
      h.openGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(h.dismissed, 1);
    });

    testWidgets('an unexpected error becomes a message, not a crash', (tester) async {
      final h = _Harness()..openThrows = StateError('boom');
      await _show(tester, h);
      await tester.tap(find.text('Work'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing, reason: 'internals must not be shown');
      expect(h.dismissed, 0);
    });

    testWidgets('closing while a window is opening does not crash', (tester) async {
      final h = _Harness()..openGate = Completer<void>();
      await _show(tester, h);
      await tester.tap(find.text('Work'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      h.openGate!.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('creating a profile', () {
    testWidgets('a name creates a profile and closes the switcher', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, 'Gaming');
      await _create(tester);
      expect(h.created, ['Gaming']);
      expect(h.dismissed, 1);
    });

    testWidgets('Enter creates too', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, 'Gaming');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(h.created, ['Gaming']);
    });

    testWidgets('the name is cleaned before it is used', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, '  Side    project \u202E ');
      await _create(tester);
      expect(h.created, ['Side project']);
    });

    testWidgets('an empty name is refused with a message', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _create(tester);
      expect(find.text('Give the profile a name.'), findsOneWidget);
      expect(h.created, isEmpty);
      expect(h.dismissed, 0);
    });

    testWidgets('a name of only spaces or invisible characters is refused', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, '   \u200B  ');
      await _create(tester);
      expect(find.text('Give the profile a name.'), findsOneWidget);
      expect(h.created, isEmpty);
    });

    testWidgets('a name already in use is refused, ignoring case', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, 'work');
      await _create(tester);
      expect(find.textContaining('already have a profile called “work”'), findsOneWidget);
      expect(h.created, isEmpty);
    });

    testWidgets('"Default" is refused because it already exists', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, 'Default');
      await _create(tester);
      expect(find.textContaining('already have a profile'), findsOneWidget);
      expect(h.created, isEmpty);
    });

    testWidgets('typing again clears the message', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _create(tester);
      expect(find.text('Give the profile a name.'), findsOneWidget);
      await _type(tester, 'G');
      expect(find.text('Give the profile a name.'), findsNothing);
    });

    testWidgets('the name is limited to 24 letters', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await _type(tester, 'x' * 40);
      await _create(tester);
      expect(h.created.single.length, 24);
    });

    testWidgets('a problem from creating is shown and the switcher stays', (tester) async {
      final h = _Harness()..createProblem = 'Could not open a new window.';
      await _show(tester, h);
      await _type(tester, 'Gaming');
      await _create(tester);
      expect(find.text('Could not open a new window.'), findsOneWidget);
      expect(h.dismissed, 0);
      // The typed name is kept so the user can try again.
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Gaming');
    });

    testWidgets('the list is re-read after a failed attempt', (tester) async {
      final h = _Harness()..createProblem = 'Could not open a new window.';
      await _show(tester, h);
      h.profiles = [...h.profiles, const ProfileEntry(id: 'gaming', name: 'Gaming')];
      await _type(tester, 'Gaming');
      await _create(tester);
      expect(
        find.descendant(of: find.byType(ListView), matching: find.text('Gaming')),
        findsOneWidget,
      );
    });

    testWidgets('a double click creates only one profile', (tester) async {
      final h = _Harness()..createGate = Completer<void>();
      await _show(tester, h);
      await _type(tester, 'Gaming');
      await _create(tester);
      await tester.tap(find.text('Create'), warnIfMissed: false);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(h.created, ['Gaming']);
      h.createGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(h.dismissed, 1);
    });
  });

  group('closing', () {
    testWidgets('Escape closes once', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(h.dismissed, 1);
    });

    testWidgets('Escape works while typing a name', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await _type(tester, 'Gam');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(h.dismissed, 1);
      expect(h.created, isEmpty);
    });

    testWidgets('the close button closes', (tester) async {
      final h = _Harness();
      await _show(tester, h);
      await tester.tap(find.byTooltip('Close (Esc)'));
      await tester.pump();
      expect(h.dismissed, 1);
    });
  });

  group('as a dialog', () {
    testWidgets('opens over the page; choosing a profile closes it', (tester) async {
      final h = _Harness();
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSwitcherPanel), findsOneWidget);
      await tester.tap(find.text('Work'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSwitcherPanel), findsNothing);
      expect(h.opened, ['work']);
      expect(find.text('open'), findsOneWidget, reason: 'the page underneath must stay');
    });

    testWidgets('Escape closes it and leaves the page alone', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSwitcherPanel), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(h.opened, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('clicking outside closes it', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSwitcherPanel), findsNothing);
    });

    testWidgets('creating from the dialog closes it', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await _type(tester, 'Gaming');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSwitcherPanel), findsNothing);
      expect(h.created, ['Gaming']);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('can be opened again and shows the profiles as they are then', (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.host(kPalettes[1]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      h.profiles = [...h.profiles, const ProfileEntry(id: 'new', name: 'Brand new')];
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Brand new'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });
  });

  group('accessibility and layout', () {
    testWidgets('rows say what they do', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = _Harness(profiles: sample(current: 'default'));
      await _show(tester, h);
      expect(find.bySemanticsLabel('Default, this window'), findsOneWidget);
      expect(find.bySemanticsLabel('Open Work in a new window'), findsOneWidget);
      expect(find.bySemanticsLabel('Open Home in a new window'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('fits a narrow window', (tester) async {
      final h = _Harness();
      await _show(tester, h, size: const Size(340, 600));
      expect(tester.takeException(), isNull);
      expect(find.text('Create'), findsOneWidget);
    });

    testWidgets('fits a short window with many profiles', (tester) async {
      final h = _Harness(
        profiles: [
          const ProfileEntry(id: 'default', name: 'Default', isCurrent: true),
          for (var i = 0; i < 30; i++) ProfileEntry(id: 'p$i', name: 'Profile $i'),
        ],
      );
      await _show(tester, h, size: const Size(700, 420));
      expect(tester.takeException(), isNull);
      // The list scrolls; the field to make a new profile is still reachable.
      expect(find.text('Create'), findsOneWidget);
    });

    testWidgets('works with larger text', (tester) async {
      final h = _Harness();
      await _show(tester, h, textScale: 1.8);
      expect(tester.takeException(), isNull);
      expect(find.text('Create'), findsOneWidget);
    });

    testWidgets('renders in every theme without errors', (tester) async {
      for (final palette in [...kPalettes, kPrivatePalette]) {
        final h = _Harness(profiles: sample(current: 'home'));
        await _show(tester, h, palette: palette);
        expect(find.text('This window'), findsOneWidget, reason: palette.id);
        expect(tester.takeException(), isNull, reason: palette.id);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('colours', () {
    test('a profile always gets the same colour', () {
      expect(profileColor('work'), profileColor('work'));
      expect(profileColor('default'), profileColor('default'));
    });

    test('different profiles get a spread of colours', () {
      final colours = {
        for (final id in ['work', 'home', 'school', 'gaming', 'family', 'travel', 'money', 'news'])
          profileColor(id),
      };
      expect(colours.length, greaterThan(3));
    });

    test('the colour is always one of the readable ones', () {
      for (final id in ['', 'a', '🔥', 'x' * 32, 'default', 'a-b_c']) {
        expect(kProfileColors, contains(profileColor(id)));
      }
    });

    test('white initials are readable on every colour', () {
      for (final c in kProfileColors) {
        expect(_contrast(Colors.white, c), greaterThanOrEqualTo(4.5), reason: '$c');
      }
    });
  });
}
