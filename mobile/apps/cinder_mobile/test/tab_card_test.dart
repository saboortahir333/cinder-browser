import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/core/theme/cinder_tokens.dart';
import 'package:cinder_mobile/features/tabs/tab_card.dart';

Widget _wrap(
  Widget child, {
  double scale = 1,
  double width = 164,
}) {
  return MaterialApp(
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: app!,
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
}

TabCard _card({
  String title = 'Example Domain',
  String subtitle = 'example.com',
  bool selected = false,
  VoidCallback? onTap,
  VoidCallback? onClose,
}) {
  return TabCard(
    title: title,
    subtitle: subtitle,
    selected: selected,
    onTap: onTap ?? () {},
    onClose: onClose ?? () {},
  );
}

void main() {
  testWidgets('shows title, host and badge letter', (tester) async {
    await tester.pumpWidget(_wrap(_card()));
    expect(find.text('Example Domain'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('E'), findsOneWidget);
  });

  testWidgets('tap and close call their callbacks', (tester) async {
    var taps = 0;
    var closes = 0;
    await tester.pumpWidget(
      _wrap(_card(onTap: () => taps++, onClose: () => closes++)),
    );
    await tester.tap(find.text('Example Domain'));
    expect(taps, 1);
    expect(closes, 0);
    await tester.tap(find.byTooltip('Close tab'));
    expect(closes, 1);
    expect(taps, 1, reason: 'closing must not also select the tab');
  });

  testWidgets('selected card has the ember outline', (tester) async {
    bool hasEmberBorder() {
      return tester
          .widgetList<DecoratedBox>(find.descendant(
            of: find.byType(TabCard),
            matching: find.byType(DecoratedBox),
          ))
          .any((d) {
        final decoration = d.decoration;
        if (decoration is! BoxDecoration) return false;
        final border = decoration.border;
        return border is Border &&
            border.top.color == EmberColors.ember &&
            border.top.width == 2;
      });
    }

    await tester.pumpWidget(_wrap(_card(selected: true)));
    expect(hasEmberBorder(), isTrue);
    await tester.pumpWidget(_wrap(_card(selected: false)));
    expect(hasEmberBorder(), isFalse);
  });

  testWidgets(
      'a 300 character title with emoji and RTL text ellipsizes without overflow',
      (tester) async {
    final title = ('مثال😀example ' * 40).substring(0, 300);
    await tester.pumpWidget(_wrap(_card(title: title, subtitle: title)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('font scale 2.0 does not overflow', (tester) async {
    await tester.pumpWidget(_wrap(
      _card(title: 'A fairly long page title that wraps over lines'),
      scale: 2,
      width: 150,
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
