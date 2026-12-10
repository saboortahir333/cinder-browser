import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinder_mobile/shared/widgets/cinder_page.dart';

void main() {
  testWidgets('CinderPage shows the title and a back button that pops',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const CinderPage(
                  title: 'Account',
                  body: Text('PAGE_BODY'),
                ),
              ),
            ),
            child: const Text('GO'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('GO'));
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('PAGE_BODY'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('PAGE_BODY'), findsNothing);
    expect(find.text('GO'), findsOneWidget);
  });

  testWidgets('CinderPage shows its actions and bottom widget', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CinderPage(
        title: 'Themes',
        actions: [Icon(Icons.add, key: Key('ACTION'))],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(40),
          child: SizedBox(height: 40, child: Text('BOTTOM_BAR')),
        ),
        body: Text('BODY'),
      ),
    ));
    expect(find.byKey(const Key('ACTION')), findsOneWidget);
    expect(find.text('BOTTOM_BAR'), findsOneWidget);
    expect(find.text('BODY'), findsOneWidget);
  });

  testWidgets('SectionCard shows its title and child', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SectionCard(title: 'Soften', child: Text('CARD_CHILD')),
      ),
    ));
    expect(find.text('Soften'), findsOneWidget);
    expect(find.text('CARD_CHILD'), findsOneWidget);
  });

  testWidgets('SectionCard works without a title', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SectionCard(child: Text('ONLY_CHILD'))),
    ));
    expect(find.text('ONLY_CHILD'), findsOneWidget);
  });
}
