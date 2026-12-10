import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/core/appearance/appearance_controller.dart';
import 'package:cinder_mobile/features/newtab/new_tab_view.dart';
import 'package:cinder_mobile/features/newtab/quick_links.dart';

Widget _page({
  VoidCallback? onSearchTap,
  ValueChanged<Uri>? onOpenLink,
  double scale = 1,
}) {
  return AppearanceScope(
    controller: AppearanceController(),
    child: MaterialApp(
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: app!,
      ),
      home: Scaffold(
        body: NewTabView(onSearchTap: onSearchTap, onOpenLink: onOpenLink),
      ),
    ),
  );
}

void main() {
  test('there are six quick links and every one is allowed by UrlPolicy', () {
    expect(kQuickLinks, hasLength(6));
    for (final link in kQuickLinks) {
      final decision =
          UrlPolicy.checkNavigation(link.uri.toString(), NavSource.link);
      expect(decision.isBlocked, isFalse, reason: link.name);
      expect(link.uri.scheme, 'https');
    }
    expect(kQuickLinks.map((l) => l.name).toSet(), hasLength(6));
  });

  testWidgets('tapping a tile calls onOpenLink with its uri', (tester) async {
    Uri? opened;
    await tester.pumpWidget(_page(onOpenLink: (u) => opened = u));
    await tester.tap(find.text('Wikipedia'));
    expect(opened, kQuickLinks.first.uri);
    expect(opened.toString(), 'https://www.wikipedia.org/');
  });

  testWidgets('tapping the search pill calls onSearchTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_page(onSearchTap: () => taps++));
    expect(find.bySemanticsLabel('Search or type an address'), findsOneWidget);
    await tester.tap(find.text('Search or type an address'));
    expect(taps, 1);
  });

  testWidgets('the wordmark Cinder appears once', (tester) async {
    await tester.pumpWidget(_page());
    expect(find.text('Cinder'), findsOneWidget);
  });

  testWidgets('font scale 2.0 at 320 dp wide does not overflow',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page(scale: 2));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Still reachable: scrolls instead of clipping.
    expect(find.text('Wikipedia'), findsOneWidget);
  });
}
