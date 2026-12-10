import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/features/browser/browser_dock.dart';
import 'package:cinder_mobile/features/browser/menu_sheet.dart';
import 'package:cinder_mobile/shared/widgets/ember_progress.dart';

Widget _wrap(Widget child, {double scale = 1}) {
  return MaterialApp(
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: app!,
    ),
    home: Scaffold(
      body: Column(
        children: [
          const Expanded(child: SizedBox()),
          child,
        ],
      ),
    ),
  );
}

BrowserDock _dock({
  String? url = 'https://www.example.com/a/path',
  double? progress,
  bool canGoBack = true,
  bool canGoForward = true,
  bool canReload = true,
  int tabCount = 3,
  VoidCallback? onBack,
}) {
  return BrowserDock(
    url: url,
    progress: progress,
    canGoBack: canGoBack,
    canGoForward: canGoForward,
    canReload: canReload,
    tabCount: tabCount,
    gradient: null,
    onSubmit: (_) {},
    onBack: onBack ?? () {},
    onForward: () {},
    onReload: () {},
    onTabs: () {},
    onMenu: () {},
  );
}

void _smallPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('back is disabled when it cannot go back', (tester) async {
    await tester.pumpWidget(_wrap(_dock(canGoBack: false)));
    final back = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.arrow_back_rounded));
    expect(back.onPressed, isNull);
    final fwd = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.arrow_forward_rounded));
    expect(fwd.onPressed, isNotNull);
  });

  testWidgets('back calls its callback when it can go back', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_wrap(_dock(onBack: () => calls++)));
    await tester.tap(find.widgetWithIcon(IconButton, Icons.arrow_back_rounded));
    expect(calls, 1);
  });

  testWidgets('tab count shows 99+ above 99', (tester) async {
    await tester.pumpWidget(_wrap(_dock(tabCount: 150)));
    expect(find.text('99+'), findsOneWidget);
    await tester.pumpWidget(_wrap(_dock(tabCount: 7)));
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('pill shows the host only and an ember line while loading',
      (tester) async {
    await tester.pumpWidget(_wrap(_dock(progress: 0.4)));
    expect(find.text('www.example.com'), findsOneWidget);
    expect(find.textContaining('a/path'), findsNothing);
    expect(find.byType(EmberProgressLine), findsOneWidget);

    await tester.pumpWidget(_wrap(_dock(progress: null)));
    expect(find.byType(EmberProgressLine), findsNothing);
  });

  testWidgets('menu sheet lists the four actions and calls back',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showCinderMenu(
              context,
              onNewTab: () => calls.add('new'),
              onAccount: () => calls.add('account'),
              onAppearance: () => calls.add('appearance'),
              onReplayWelcome: () => calls.add('replay'),
            ),
            child: const Text('OPEN'),
          ),
        ),
      ),
    ));

    const rows = {
      'New tab': 'new',
      'Account and sync': 'account',
      'Themes and wallpapers': 'appearance',
      'Replay welcome': 'replay',
    };
    for (final entry in rows.entries) {
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      for (final label in rows.keys) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(calls.last, entry.value);
      expect(find.text(entry.key), findsNothing, reason: 'sheet closed');
    }
    expect(calls, ['new', 'account', 'appearance', 'replay']);
  });

  testWidgets('a 300 character host with emoji and RTL text does not overflow',
      (tester) async {
    _smallPhone(tester);
    final host = ('مثال😀example' * 40).substring(0, 300);
    expect(host.length, 300);
    await tester.pumpWidget(_wrap(_dock(url: 'https://$host/', progress: 0.5)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('font scale 2.0 at 320 dp wide does not overflow the dock',
      (tester) async {
    _smallPhone(tester);
    await tester.pumpWidget(_wrap(_dock(tabCount: 150), scale: 2));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('font scale 2.0 at 320 dp wide does not overflow the menu sheet',
      (tester) async {
    _smallPhone(tester);
    await tester.pumpWidget(MaterialApp(
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: app!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showCinderMenu(
              context,
              onNewTab: () {},
              onAccount: () {},
              onAppearance: () {},
              onReplayWelcome: () {},
            ),
            child: const Text('OPEN'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('New tab'), findsOneWidget);
  });
}
