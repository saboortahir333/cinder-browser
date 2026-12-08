import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/security/cookie_summary.dart';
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

    const secureView = ConnectionView(
      kind: ConnectionKind.secure,
      label: 'Connection secure',
      summary: 'Detail text here.',
    );

    Widget host({
      ConnectionView view = secureView,
      CertificateSecurityState? certificate,
      VoidCallback? onViewCertificate,
      Future<CookieSummary?>? cookies,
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
                view: view,
                certificate: certificate,
                onViewCertificate: onViewCertificate,
                cookies: cookies,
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
      await tester.pumpWidget(host(view: connectionView(url: 'http://example.com/', state: null, loading: false)));
      expect(find.text('Connection not secure'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('a connection with a problem opens with its reasons showing', (tester) async {
      final view = connectionView(
        url: 'https://example.com/',
        state: const VisibleSecurityState(
          level: SecurityLevel.insecureBroken,
          certificate: CertificateSecurityState(networkError: 'net::ERR_CERT_DATE_INVALID'),
        ),
        loading: false,
      );
      await tester.pumpWidget(host(view: view));
      expect(find.text('Connection not secure'), findsOneWidget);
      expect(find.text('The certificate has expired or is not valid yet.'), findsOneWidget);
      expect(find.byIcon(Icons.gpp_bad_outlined), findsOneWidget);
    });

    testWidgets('a page the engine never reported on is "not confirmed", never "secure"', (tester) async {
      final view = connectionView(url: 'https://example.com/', state: null, loading: false);
      await tester.pumpWidget(host(view: view));
      expect(find.text('Connection not confirmed'), findsOneWidget);
      expect(find.text('Connection secure'), findsNothing);
    });

    testWidgets('TLS and certificate facts show, and View certificate calls back', (tester) async {
      var opened = 0;
      final cert = CertificateSecurityState(
        protocol: 'TLS 1.3',
        cipher: 'AES_128_GCM',
        keyExchangeGroup: 'X25519',
        subjectName: 'example.com',
        issuer: 'Example CA',
        validTo: DateTime.utc(2030, 1, 2),
        chain: [Uint8List.fromList([1, 2, 3])],
      );
      await tester.pumpWidget(host(certificate: cert, onViewCertificate: () => opened++));
      await tester.tap(find.text('Connection secure'));
      await tester.pump();
      expect(find.text('Example CA'), findsOneWidget);
      expect(find.text('TLS 1.3'), findsOneWidget);
      expect(find.text('X25519'), findsOneWidget);
      expect(find.text('AES_128_GCM'), findsOneWidget);
      await tester.tap(find.text('View certificate…'));
      expect(opened, 1);
    });

    CookieSummary jar(int n) => CookieSummary(
          total: n,
          cookies: [
            for (var i = 0; i < n && i < 3; i++)
              CookieInfo(
                name: 'cookie$i',
                domain: '.example.com',
                path: '/',
                secure: i == 0,
                httpOnly: false,
                session: i != 1,
                expires: i == 1 ? DateTime.utc(2031, 5, 6) : null,
              ),
          ],
        );

    testWidgets('cookies: no row without a read, "…" while reading, then the count', (tester) async {
      await tester.pumpWidget(host());
      expect(find.text('Cookies'), findsNothing);

      final done = Completer<CookieSummary?>();
      await tester.pumpWidget(host(cookies: done.future));
      expect(find.text('Cookies'), findsOneWidget);
      expect(find.text('…'), findsOneWidget);
      done.complete(jar(3));
      await tester.pump();
      expect(find.text('3 in use'), findsOneWidget);
    });

    testWidgets('cookies: none, and unavailable, are said plainly', (tester) async {
      await tester.pumpWidget(host(cookies: Future.value(const CookieSummary(cookies: [], total: 0))));
      await tester.pump();
      expect(find.text('None'), findsOneWidget);
      await tester.pumpWidget(host(cookies: Future<CookieSummary?>.value(null)));
      await tester.pump();
      expect(find.text('Unavailable'), findsOneWidget);
    });

    testWidgets('cookies: the list shows names, who set them and when they end, and "and N more"', (tester) async {
      await tester.pumpWidget(host(cookies: Future.value(jar(45))));
      await tester.pump();
      expect(find.text('45 in use'), findsOneWidget);
      expect(find.text('cookie0'), findsNothing);
      await tester.tap(find.text('Cookies'));
      await tester.pump();
      expect(find.text('cookie0'), findsOneWidget);
      expect(find.text('.example.com · Session · Secure'), findsOneWidget);
      expect(find.text('.example.com · Expires 2031-05-06'), findsOneWidget);
      expect(find.text('and 15 more'), findsOneWidget);
      expect(find.textContaining('never read or kept'), findsOneWidget);
    });

    testWidgets('a problem reported after the panel opened unfolds by itself', (tester) async {
      final up = ValueNotifier<ConnectionView>(secureView);
      await tester.pumpWidget(_app((_) => ValueListenableBuilder<ConnectionView>(
            valueListenable: up,
            builder: (_, v, _) => SingleChildScrollView(
              child: SiteInfoPanel(
                palette: _p,
                origin: 'https://example.com',
                view: v,
                shieldsOn: true,
                onShieldsChanged: (_) {},
                blockedCount: 0,
                trackersEnabled: true,
                filterConnected: ValueNotifier<bool>(true),
                store: store,
                onClearData: () {},
                onPrivacySettings: () {},
                onAllPermissions: () {},
              ),
            ),
          )));
      expect(find.textContaining('Parts of this page'), findsNothing);
      up.value = connectionView(
        url: 'https://example.com/',
        state: const VisibleSecurityState(level: SecurityLevel.neutral, issues: ['displayed-mixed-content']),
        loading: false,
      );
      await tester.pump();
      expect(find.text('Connection not fully secure'), findsOneWidget);
      expect(find.textContaining('Parts of this page'), findsOneWidget);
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
      await tester.pumpWidget(host(view: connectionView(url: 'cinder://newtab', state: null, loading: false)));
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Cinder page'), findsOneWidget);
    });
  });
}
