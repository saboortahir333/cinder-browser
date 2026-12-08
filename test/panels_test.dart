import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/site_permissions.dart';
import 'package:saboor_browser/services/cloud_store.dart';
import 'package:saboor_browser/ui/chrome/panels.dart';

class _Keys implements VaultKeySource {
  @override
  String? userId = 'u';
  @override
  Uint8List? masterKey = Uint8List(32);
  @override
  Future<void> invalidateKey() async {}
}

class _Api implements RecordApi {
  @override
  dynamic noSuchMethod(Invocation i) async => <RecordRow>[];
}

BrowserPalette get _p => kPalettes.first;

Widget _app(Widget Function(BuildContext) body, {Size size = const Size(1000, 700), bool reduce = false}) {
  return MediaQuery(
    data: MediaQueryData(size: size, disableAnimations: reduce),
    child: MaterialApp(
      home: Scaffold(
        body: Builder(builder: body),
      ),
    ),
  );
}

void main() {
  group('showAnchoredPanel', () {
    testWidgets('opens under the anchor and closes on an outside tap', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app((ctx) => Center(
            child: TextButton(
              onPressed: () => showAnchoredPanel<void>(
                ctx,
                anchor: const Rect.fromLTWH(100, 40, 30, 30),
                palette: _p,
                width: 300,
                builder: (_) => const SizedBox(height: 80, child: Center(child: Text('panel body'))),
              ),
              child: const Text('open'),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('panel body'), findsOneWidget);

      final box = tester.getRect(find.ancestor(of: find.text('panel body'), matching: find.byType(Material)).first);
      expect(box.left, 100);
      expect(box.top, closeTo(76, 0.5)); // anchor bottom (70) + 6
      expect(box.width, 300);

      await tester.tapAt(const Offset(800, 600));
      await tester.pumpAndSettle();
      expect(find.text('panel body'), findsNothing);
    });

    testWidgets('right aligned panels never leave the window', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app(size: const Size(500, 600), (ctx) => Center(
            child: TextButton(
              onPressed: () => showAnchoredPanel<void>(
                ctx,
                anchor: const Rect.fromLTWH(470, 10, 24, 24),
                alignRight: true,
                palette: _p,
                width: 600, // wider than the window
                builder: (_) => const SizedBox(height: 50, child: Text('wide')),
              ),
              child: const Text('open'),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final r = tester.getRect(find.ancestor(of: find.text('wide'), matching: find.byType(Material)).first);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(500));
    });

    testWidgets('Escape closes it and a result can be returned', (tester) async {
      String? result = 'unset';
      await tester.pumpWidget(_app((ctx) => Center(
            child: TextButton(
              onPressed: () async {
                result = await showAnchoredPanel<String>(
                  ctx,
                  anchor: const Rect.fromLTWH(10, 10, 20, 20),
                  palette: _p,
                  builder: (c) => PanelRow(palette: _p, label: 'Pick', onTap: () => Navigator.pop(c, 'picked')),
                );
              },
              child: const Text('open'),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick'));
      await tester.pumpAndSettle();
      expect(result, 'picked');

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('no animation when the system disables them', (tester) async {
      await tester.pumpWidget(_app(reduce: true, (ctx) => Center(
            child: TextButton(
              onPressed: () => showAnchoredPanel<void>(
                ctx,
                anchor: const Rect.fromLTWH(10, 10, 20, 20),
                palette: _p,
                builder: (_) => const Text('instant'),
              ),
              child: const Text('open'),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump();
      expect(find.text('instant'), findsOneWidget);
    });
  });

  group('MenuPanel', () {
    MenuPanel panel({
      List<MenuEntry>? entries,
      void Function(String)? onSelect,
      Widget? promo,
      VoidCallback? onAccount,
      String? signIn = 'Sign in',
    }) => MenuPanel(
      palette: _p,
      entries: entries ??
          const [
            MenuAction('new-tab', Icons.add, 'New tab', shortcut: 'Ctrl+T'),
            MenuSeparator(),
            MenuAction('more', Icons.build_outlined, 'More tools', chevron: true, expanded: false),
            MenuZoom(),
          ],
      onSelect: onSelect ?? (_) {},
      zoomLabel: '110%',
      onZoomOut: () {},
      onZoomIn: () {},
      onZoomReset: () {},
      accountTitle: 'Cinder account',
      accountSubtitle: 'Sync bookmarks',
      signInLabel: signIn,
      onAccount: onAccount,
      promo: promo,
    );

    testWidgets('shows shortcuts, chevrons, the zoom row and the account row', (tester) async {
      await tester.pumpWidget(_app((_) => SingleChildScrollView(child: panel(onAccount: () {}))));
      expect(find.text('New tab'), findsOneWidget);
      expect(find.text('Ctrl+T'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      expect(find.text('110%'), findsOneWidget);
      expect(find.text('Cinder account'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Sign in'), findsOneWidget);
    });

    testWidgets('selecting a row reports its id', (tester) async {
      String? picked;
      await tester.pumpWidget(_app((_) => SingleChildScrollView(child: panel(onSelect: (id) => picked = id))));
      await tester.tap(find.text('New tab'));
      expect(picked, 'new-tab');
    });

    testWidgets('no account row without onAccount (private windows)', (tester) async {
      await tester.pumpWidget(_app((_) => SingleChildScrollView(child: panel())));
      expect(find.text('Cinder account'), findsNothing);
    });

    testWidgets('an expandable row points down when open', (tester) async {
      await tester.pumpWidget(_app((_) => SingleChildScrollView(
            child: panel(entries: const [
              MenuAction('more', Icons.build_outlined, 'More tools', chevron: true, expanded: true),
            ]),
          )));
      expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    });

    testWidgets('rows are keyboard operable (Enter activates)', (tester) async {
      String? picked;
      await tester.pumpWidget(_app((_) => SingleChildScrollView(
            child: panel(onSelect: (id) => picked = id, entries: const [
              MenuAction('new-tab', Icons.add, 'New tab'),
              MenuAction('private', Icons.add, 'Private'),
            ]),
          )));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(picked, isNotNull);
    });
  });

  group('MascotCard', () {
    testWidgets('shows title, body, action and dismiss', (tester) async {
      var acted = 0, closed = 0;
      await tester.pumpWidget(_app((_) => Center(
            child: SizedBox(
              width: 340,
              child: MascotCard(
                palette: _p,
                title: 'Ash has your back',
                body: 'Trackers are blocked.',
                action: 'Do it',
                onAction: () => acted++,
                onClose: () => closed++,
              ),
            ),
          )));
      expect(find.text('Ash has your back'), findsOneWidget);
      expect(find.text('Trackers are blocked.'), findsOneWidget);
      await tester.tap(find.text('Do it'));
      await tester.tap(find.byTooltip('Dismiss'));
      expect(acted, 1);
      expect(closed, 1);
      expect(tester.takeException(), isNull);
    });

    test('card text stays readable on every theme', () {
      for (final p in [...kPalettes, kPrivatePalette]) {
        final g = guardGradient(p);
        for (final c in g.colors) {
          expect(contrastRatio(Colors.white, c), greaterThanOrEqualTo(4.5), reason: '${p.id} $c');
        }
      }
    });
  });

  group('SiteInfoPanel', () {
    late SitePermissionStore store;
    setUp(() => store = SitePermissionStore(
          cloud: CloudStore(api: _Api(), keys: _Keys(), profileId: 'default', autoFlush: false),
          isPrivate: true,
        ));

    Widget host({
      SiteConnection connection = SiteConnection.secure,
      bool shields = true,
      int blocked = 0,
      bool trackersOn = true,
      ValueListenable<bool>? filterUp,
      ValueChanged<bool>? onShields,
      VoidCallback? onClear,
      VoidCallback? onPrivacy,
    }) => _app((_) => Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: SiteInfoPanel(
                palette: _p,
                origin: 'https://example.com',
                connection: connection,
                connectionDetail: 'Detail text here.',
                shieldsOn: shields,
                onShieldsChanged: onShields ?? (_) {},
                blockedCount: blocked,
                trackersEnabled: trackersOn,
                filterConnected: filterUp ?? ValueNotifier<bool>(true),
                store: store,
                onClearData: onClear ?? () {},
                onPrivacySettings: onPrivacy ?? () {},
                onAllPermissions: () {},
              ),
            ),
          ),
        ));

    testWidgets('secure site: host, Connection secure, protected card, actions', (tester) async {
      await tester.pumpWidget(host(blocked: 3));
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('Connection secure'), findsOneWidget);
      expect(find.text('Cinder is on guard'), findsOneWidget);
      expect(find.textContaining('3 trackers blocked'), findsOneWidget);
      expect(find.text('Clear cookies and site data'), findsOneWidget);
      expect(find.text('Privacy settings'), findsOneWidget);
    });

    testWidgets('one blocked tracker is singular', (tester) async {
      await tester.pumpWidget(host(blocked: 1));
      expect(find.textContaining('1 tracker blocked'), findsOneWidget);
    });

    testWidgets('connection row expands to the honest detail text', (tester) async {
      await tester.pumpWidget(host());
      expect(find.text('Detail text here.'), findsNothing);
      await tester.tap(find.text('Connection secure'));
      await tester.pump();
      expect(find.text('Detail text here.'), findsOneWidget);
    });

    testWidgets('http site is flagged as not secure', (tester) async {
      await tester.pumpWidget(host(connection: SiteConnection.insecure));
      expect(find.text('Connection not secure'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('the protection switch reports changes and updates the card', (tester) async {
      bool? changed;
      await tester.pumpWidget(host(onShields: (v) => changed = v));
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(changed, isFalse);
      expect(find.text('Protections are off here'), findsOneWidget);
      expect(find.text('Tracker and ad blocking is off'), findsOneWidget);
    });

    testWidgets('never claims protection while the request filter is not attached', (tester) async {
      final up = ValueNotifier<bool>(false);
      await tester.pumpWidget(host(filterUp: up, blocked: 5));
      expect(find.text('Protection is not running'), findsOneWidget);
      expect(find.text('Cinder is on guard'), findsNothing);
      expect(find.textContaining('You’re protected'), findsNothing);
      expect(find.text('Tracker and ad blocking is unavailable'), findsOneWidget);

      // It recovers on its own when the filter reconnects.
      up.value = true;
      await tester.pump();
      expect(find.text('Cinder is on guard'), findsOneWidget);
      expect(find.text('Protection is not running'), findsNothing);
    });

    testWidgets('global tracker blocking off is reported, not "on guard"', (tester) async {
      await tester.pumpWidget(host(trackersOn: false));
      expect(find.text('Tracker blocking is off'), findsOneWidget);
      expect(find.text('Cinder is on guard'), findsNothing);
    });

    testWidgets('clear data and privacy settings call back', (tester) async {
      var cleared = 0, privacy = 0;
      await tester.pumpWidget(host(onClear: () => cleared++, onPrivacy: () => privacy++));
      await tester.tap(find.text('Clear cookies and site data'));
      await tester.tap(find.text('Privacy settings'));
      expect(cleared, 1);
      expect(privacy, 1);
    });

    testWidgets('permissions list opens and changes a decision', (tester) async {
      await tester.pumpWidget(host());
      await tester.tap(find.text('Permissions'));
      await tester.pump();
      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('Motion sensors'), findsNothing); // never user-facing
      store.set('https://example.com', SitePermission.camera, SiteDecision.block);
      await tester.pump();
      expect(find.text('1 changed'), findsOneWidget);
    });

    testWidgets('internal pages show no protection controls', (tester) async {
      await tester.pumpWidget(host(connection: SiteConnection.internal));
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Cinder page'), findsOneWidget);
    });
  });
}
