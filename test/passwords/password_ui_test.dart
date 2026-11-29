import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/passwords/login_flow.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_manager.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/suggestions.dart';
import 'package:saboor_browser/security/secret_clipboard.dart';
import 'package:saboor_browser/security/user_verifier.dart';
import 'package:saboor_browser/ui/passwords/login_suggestion_popup.dart';
import 'package:saboor_browser/ui/passwords/password_manager_dialog.dart';
import 'package:saboor_browser/ui/passwords/save_password_bubble.dart';

class _NoClipboard implements SecretClipboard {
  @override
  Future<bool> copy(String secret) async => true;
  @override
  Future<void> clearNow() async {}
  @override
  void dispose() {}
}

class _Verifier implements UserVerifier {
  _Verifier(this.result);
  final VerifyResult result;
  final List<String> reasons = [];
  @override
  Future<VerifyResult> verify(String reason) async {
    reasons.add(reason);
    return result;
  }
}

final BrowserPalette _palette = kPalettes.first;

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Align(alignment: Alignment.topRight, child: child),
  ),
);

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('Save password bubble', () {
    Future<
      ({
        List<(String, String)> saved,
        List<String> events,
      })
    >
    pump(
      WidgetTester tester,
      SaveOffer offer,
    ) async {
      _bigScreen(tester);
      final saved = <(String, String)>[];
      final events = <String>[];
      await tester.pumpWidget(
        _host(
          SavePasswordBubble(
            palette: _palette,
            offer: offer,
            onSave: (u, p) => saved.add((u, p)),
            onNever: () => events.add('never'),
            onDismiss: () => events.add('dismiss'),
          ),
        ),
      );
      return (saved: saved, events: events);
    }

    const offer = SaveOffer(
      origin: 'https://example.com',
      username: 'ann',
      password: 'hunter2-XYZ-pw',
    );

    testWidgets('names the site, keeps the password hidden, and saves what is shown', (tester) async {
      final r = await pump(tester, offer);
      expect(find.text('Save password?'), findsOneWidget);
      expect(find.text('example.com'), findsWidgets);
      // The password is a masked field.
      final field = tester.widget<TextField>(find.widgetWithText(TextField, 'Password'));
      expect(field.obscureText, isTrue);

      await tester.tap(find.text('Save'));
      expect(r.saved, [('ann', 'hunter2-XYZ-pw')]);
    });

    testWidgets('saves an edited user name and password', (tester) async {
      final r = await pump(tester, offer);
      await tester.enterText(find.widgetWithText(TextField, 'User name'), '  ann@example.com ');
      await tester.enterText(find.widgetWithText(TextField, 'Password'), 'new-pass-Q9!');
      await tester.pump();
      await tester.tap(find.text('Save'));
      expect(r.saved, [('ann@example.com', 'new-pass-Q9!')]);
    });

    testWidgets('Not now, close and Never each say so', (tester) async {
      final r = await pump(tester, offer);
      await tester.tap(find.text('Not now'));
      await tester.tap(find.byTooltip('Not now'));
      await tester.tap(find.text('Never'));
      expect(r.events, ['dismiss', 'dismiss', 'never']);
      expect(r.saved, isEmpty);
    });

    testWidgets('cannot save an empty password', (tester) async {
      final r = await pump(tester, offer);
      await tester.enterText(find.widgetWithText(TextField, 'Password'), '');
      await tester.pump();
      await tester.tap(find.text('Save'), warnIfMissed: false);
      expect(r.saved, isEmpty);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('large system text does not push the buttons out of the bubble', (tester) async {
      _bigScreen(tester);
      var saved = 0;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: SavePasswordBubble(
                palette: _palette,
                offer: const SaveOffer(
                  origin: 'https://example.com',
                  username: 'ann',
                  password: 'hunter2-XYZ-pw',
                  generated: true,
                ),
                onSave: (_, _) => saved++,
                onNever: () {},
                onDismiss: () {},
              ),
            ),
          ),
        ),
      );
      // A RenderFlex overflow would fail the test on its own; Save must also
      // still be on screen and tappable.
      await tester.tap(find.text('Save'));
      expect(saved, 1);
    });

    testWidgets('an update is labelled as one, and a generated password says so', (tester) async {
      await pump(
        tester,
        const SaveOffer(
          origin: 'https://example.com',
          username: 'ann',
          password: 'pw-long-enough-1',
          existingId: 'id1',
          generated: true,
        ),
      );
      expect(find.text('Update password?'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Cinder generated this password.'), findsOneWidget);
    });
  });

  group('Login drop-down', () {
    late PasswordVault vault;
    setUp(() {
      var tick = 1000;
      vault = PasswordVault.memory(clock: () => tick += 10);
    });

    Future<List<SuggestionItem>> pump(
      WidgetTester tester,
      SuggestionList list, {
      List<String>? manage,
    }) async {
      _bigScreen(tester);
      final picked = <SuggestionItem>[];
      await tester.pumpWidget(
        _host(
          LoginSuggestionPopup(
            palette: _palette,
            list: list,
            pageOrigin: list.origin,
            width: 380,
            onPick: picked.add,
            onManage: () => manage?.add('manage'),
          ),
        ),
      );
      return picked;
    }

    testWidgets('lists the saved logins of the site and fills the one tapped', (tester) async {
      vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-1-long-enough');
      vault.save(origin: 'https://example.com', username: 'bob', password: 'pw-2-long-enough');
      final list = SuggestionList.build(
        vault: vault,
        pageUrl: 'https://example.com/login',
        origin: 'https://example.com',
        kind: FieldKind.user,
      )!;
      final picked = await pump(tester, list);
      expect(find.text('ann'), findsOneWidget);
      expect(find.text('bob'), findsOneWidget);
      // Passwords are never drawn, only dots.
      expect(find.textContaining('pw-1'), findsNothing);
      expect(find.text('Manage passwords…'), findsOneWidget);

      await tester.tap(find.text('ann'));
      expect(picked, hasLength(1));
      expect((picked.single as LoginSuggestion).entry.username, 'ann');
    });

    testWidgets('a new-password field offers a strong password, not logins', (tester) async {
      vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-1-long-enough');
      final list = SuggestionList.build(
        vault: vault,
        pageUrl: 'https://example.com/signup',
        origin: 'https://example.com',
        kind: FieldKind.newPass,
      )!;
      final picked = await pump(tester, list);
      expect(find.text('Suggest strong password'), findsOneWidget);
      expect(find.text('ann'), findsNothing);
      await tester.tap(find.text('Suggest strong password'));
      expect(picked.single, isA<GeneratePasswordSuggestion>());
    });

    testWidgets('the highlighted line follows the arrow keys and "Manage" is reachable', (tester) async {
      vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-1-long-enough');
      final list = SuggestionList.build(
        vault: vault,
        pageUrl: 'https://example.com/login',
        origin: 'https://example.com',
        kind: FieldKind.user,
      )!;
      final manage = <String>[];
      await pump(tester, list, manage: manage);
      list.move(SuggestionKey.down);
      expect(list.highlight, 0);
      await tester.tap(find.text('Manage passwords…'));
      expect(manage, ['manage']);
    });
  });

  group('Password manager dialog', () {
    late PasswordManager manager;
    var tick = 1000;

    setUp(() {
      manager = PasswordManager(
        vault: PasswordVault.memory(clock: () => tick += 10),
        clipboard: _NoClipboard(),
      );
    });
    tearDown(() => manager.dispose());

    Future<void> open(WidgetTester tester, {UserVerifier? verifier, String query = ''}) async {
      _bigScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showPasswordManager(
                    context,
                    palette: _palette,
                    manager: manager,
                    verifier: verifier ?? NoUserVerifier(),
                    initialQuery: query,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('an empty vault explains itself and offers import', (tester) async {
      await open(tester);
      expect(find.text('Passwords'), findsOneWidget);
      expect(find.text('No saved passwords yet'), findsOneWidget);
      expect(find.text('Import from Chrome, Edge or Firefox'), findsOneWidget);
    });

    testWidgets('lists logins by site, filters them, and never shows a password', (tester) async {
      manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1');
      manager.vault.save(origin: 'https://other.org', username: 'bob', password: 'pw-two-long-2');
      await open(tester);
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('other.org'), findsOneWidget);
      expect(find.text('ann'), findsOneWidget);
      expect(find.text('pw-one-long-1'), findsNothing);
      expect(find.text('2 saved passwords'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'other');
      await tester.pumpAndSettle();
      expect(find.text('example.com'), findsNothing);
      expect(find.text('other.org'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();
      expect(find.textContaining('No passwords match'), findsOneWidget);
    });

    testWidgets('opens already filtered to a site', (tester) async {
      manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1');
      manager.vault.save(origin: 'https://other.org', username: 'bob', password: 'pw-two-long-2');
      await open(tester, query: 'example');
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('other.org'), findsNothing);
    });

    testWidgets('copying a password asks Windows first and is refused when Windows says no', (tester) async {
      manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1');
      final verifier = _Verifier(VerifyResult.denied);
      await open(tester, verifier: verifier);
      await tester.tap(find.byTooltip('Copy password'));
      await tester.pumpAndSettle();
      expect(verifier.reasons, hasLength(1));
      expect(verifier.reasons.single, contains('example.com'));
      expect(find.text('Windows could not confirm it is you.'), findsOneWidget);
      expect(find.textContaining('Password copied'), findsNothing);
    });

    testWidgets('a second prompt while one is open says so', (tester) async {
      manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1');
      await open(tester, verifier: _Verifier(VerifyResult.busy));
      await tester.tap(find.byTooltip('Copy password'));
      await tester.pumpAndSettle();
      expect(find.textContaining('security prompt is already open'), findsOneWidget);
    });

    testWidgets('copying a password goes ahead when Windows confirms', (tester) async {
      manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1');
      await open(tester, verifier: _Verifier(VerifyResult.verified));
      await tester.tap(find.byTooltip('Copy password'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Password copied'), findsOneWidget);
    });

    testWidgets('deleting a login asks first, then removes it', (tester) async {
      final e = manager.vault.save(origin: 'https://example.com', username: 'ann', password: 'pw-one-long-1').entry!;
      await open(tester);
      await tester.tap(find.text('example.com'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this password?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(manager.vault.logins.where((x) => x.id == e.id), isEmpty);
    });
  });
}
