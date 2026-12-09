import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/main.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/services/app_services.dart'
    show AppServices, LaunchOptions;
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart' show UrlBarFrame;
import 'package:saboor_browser/ui/chrome/panels.dart' show PanelSurface;
import 'package:saboor_browser/ui/start/cards/privacy_card.dart' show PrivacyCard;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  const palette = BrowserPalette(
    id: 'test',
    name: 'Test palette',
    subtitle: 'Test subtitle',
    tag: 'Test tag',
    accent: Color(0xFF2878D0),
    chrome: Color(0xFFF0F6FC),
    raised: Color(0xFFDDEAF6),
    soft: Color(0xFFC4D8EA),
    ink: Color(0xFF172B3C),
    muted: Color(0xFF586F82),
  );

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('DevTools port notice', () {
    tearDown(() => AppServices.launch = const LaunchOptions());

    Future<void> pumpShell(WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BrowserShell(
            palette: palette,
            onPaletteSelected: _ignorePalette,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a normal launch shows no notice (the port is closed)', (
      tester,
    ) async {
      AppServices.launch = const LaunchOptions();
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('devtools-port-notice')), findsNothing);
    });

    testWidgets('the opt-in launch says on screen that the port is open', (
      tester,
    ) async {
      AppServices.launch = const LaunchOptions(devToolsPort: 50123);
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('devtools-port-notice')), findsOneWidget);
      expect(find.textContaining('127.0.0.1:50123'), findsOneWidget);
      expect(find.textContaining('--cinder-devtools'), findsOneWidget);
    });
  });

  testWidgets('browser shell shows its new-tab page', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();
    await tester.pump();

    // The start page greets by time of day, so accept any of the variants.
    const greetings = {'Good morning', 'Good afternoon', 'Good evening'};
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && greetings.contains(widget.data),
      ),
      findsOneWidget,
    );
    expect(find.text('Top sites'), findsOneWidget);
    expect(find.text('Add shortcut'), findsOneWidget);
    expect(find.byTooltip('New tab'), findsOneWidget);
    expect(find.byTooltip('Appearance settings'), findsOneWidget);
  });

  group('home page Customize menu', () {
    Future<void> pumpHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Finder menuItem(String label) =>
        find.descendant(of: find.byType(PanelSurface), matching: find.text(label));

    testWidgets('lists the cards with a check on those that are on', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
      for (final label in ['Top sites', 'Weather', 'Privacy', 'Downloads', 'Bookmarks', 'Recently closed', 'Recent pages', 'Themes & wallpapers…']) {
        expect(menuItem(label), findsOneWidget, reason: label);
      }
      // Every card starts on, so there is a check mark per card (not on Themes).
      expect(find.descendant(of: find.byType(PanelSurface), matching: find.byIcon(Icons.check_rounded)), findsNWidgets(7));
    });

    testWidgets('turns a card off and back on', (tester) async {
      await pumpHome(tester);
      expect(find.byType(PrivacyCard), findsOneWidget);

      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Privacy'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyCard), findsNothing);

      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Privacy'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyCard), findsOneWidget);
    });

    testWidgets('hides the top sites block and brings it back', (tester) async {
      await pumpHome(tester);
      expect(find.text('Top sites'), findsOneWidget);
      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Top sites'));
      await tester.pumpAndSettle();
      expect(find.text('Top sites'), findsNothing);
      expect(find.text('Add shortcut'), findsNothing);
    });

    testWidgets('a card hides itself from its own menu', (tester) async {
      await pumpHome(tester);
      final more = find.descendant(of: find.byType(PrivacyCard), matching: find.byIcon(Icons.more_horiz_rounded));
      await tester.ensureVisible(more); // the cards sit below the fold of the page
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Hide this card'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyCard), findsNothing);
    });

    testWidgets('Themes & wallpapers opens the appearance dialog', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
      await tester.tap(menuItem('Themes & wallpapers…'));
      await tester.pumpAndSettle();
      expect(find.text('Customize your browser themes and daily landscape wallpapers.'), findsOneWidget);
    });
  });

  testWidgets('address bar text does not mirror into the start-page search box and the dropdown matches its width', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();
    await tester.pump();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2)); // address bar + start-page search box
    final addressBar = fields.at(0);
    final startBox = fields.at(1);

    await tester.tap(addressBar);
    await tester.pump();
    await tester.enterText(addressBar, 'fast');
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.widget<TextField>(addressBar).controller!.text, 'fast');
    expect(tester.widget<TextField>(startBox).controller!.text, isEmpty);

    // Suggestions appear (typed search first, plus the well-known site).
    expect(find.textContaining('Search Google for'), findsOneWidget);
    expect(find.text('Fast.com (speed test)'), findsOneWidget);

    // The dropdown is exactly as wide as the address bar frame.
    final bar = tester.getSize(find.byType(UrlBarFrame));
    final dropdown = tester.getSize(find.ancestor(
      of: find.textContaining('Search Google for'),
      matching: find.byType(ListView),
    ).first);
    expect(dropdown.width, closeTo(bar.width, 4.0)); // minus the 1.5 px border each side
  });

  testWidgets('new-tab button adds an independent tab', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('New tab'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('New tab'), findsNWidgets(2));
  });

  testWidgets('tab context menu can duplicate a tab', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();

    await tester.tap(
      find.text('New tab').first,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();

    expect(find.text('Duplicate tab'), findsOneWidget);
    await tester.tap(find.text('Duplicate tab'));
    await tester.pumpAndSettle();

    expect(find.text('New tab'), findsNWidgets(2));
  });

  testWidgets('new-tab shortcut context menu offers page actions', (
    tester,
  ) async {
    // The start page is taller than the default 800x600 test surface.
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Wikipedia'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    expect(find.text('Open in new tab'), findsOneWidget);
    expect(find.text('Add bookmark'), findsOneWidget);
  });

  testWidgets('home page background opens its context menu', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Top sites'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    // The page itself now has an "Add shortcut" tile, so look inside the menu.
    final menuItem = find.descendant(
      of: find.byType(PanelSurface),
      matching: find.text('Add shortcut'),
    );
    expect(find.text('New tab'), findsWidgets);
    expect(menuItem, findsOneWidget);
    await tester.tap(menuItem);
    await tester.pumpAndSettle();
    expect(find.text('Add Shortcut'), findsOneWidget);
  });

  testWidgets('menu button opens a Firefox-style panel with Ash and grouped actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();

    expect(find.text('Ash has your back'), findsOneWidget);
    expect(find.text('Cinder account'), findsOneWidget);
    expect(find.text('New tab'), findsWidgets);
    expect(find.text('Ctrl+T'), findsOneWidget);
    expect(find.text('Zoom'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Privacy and security'), findsOneWidget);
    // The rarely used tools sit behind "More tools" until opened.
    expect(find.text('Developer tools'), findsNothing);
    await tester.tap(find.text('More tools'));
    await tester.pumpAndSettle();
    expect(find.text('Developer tools'), findsOneWidget);
    expect(find.text('Compatibility rendering'), findsOneWidget);

    // Escape closes the panel.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Ash has your back'), findsNothing);
  });

  testWidgets('dismissing the menu banner swaps it for the default-browser row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    expect(find.text('Make Cinder your default browser'), findsNothing);

    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('Ash has your back'), findsNothing);
    expect(find.text('Make Cinder your default browser'), findsOneWidget);
  });

  testWidgets('a menu item closes the panel and runs its action', (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Themes & wallpapers'));
    await tester.pumpAndSettle();
    expect(find.text('Ash has your back'), findsNothing);
    expect(find.byType(Dialog), findsWidgets);
  });

  testWidgets('chrome never makes unverifiable TLS/PQC claims', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BrowserShell(palette: palette, onPaletteSelected: _ignorePalette),
      ),
    );
    await tester.pump();

    expect(find.text('WebView2 TLS'), findsNothing);
    expect(find.text('Hybrid PQC'), findsNothing);
    expect(find.text('Standard TLS'), findsNothing);
  });
}

void _ignorePalette(BrowserPalette _) {}
