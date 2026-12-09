import 'package:cinder_mobile/core/appearance/appearance_controller.dart';
import 'package:cinder_mobile/features/address_bar/address_bar.dart';
import 'package:cinder_mobile/features/newtab/new_tab_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('address bar shows only the host while idle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddressBar(
            url: 'https://www.example.com/a/long/path?q=1',
            onSubmit: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('www.example.com'), findsOneWidget);
    expect(find.textContaining('long/path'), findsNothing);
  });

  testWidgets('address bar submits what was typed', (tester) async {
    String? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddressBar(url: null, onSubmit: (v) => submitted = v),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'flutter dev');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    expect(submitted, 'flutter dev');
  });

  testWidgets('new tab page renders', (tester) async {
    await tester.pumpWidget(
      AppearanceScope(
        controller: AppearanceController(),
        child: const MaterialApp(home: Scaffold(body: NewTabView())),
      ),
    );
    expect(find.text('Cinder'), findsOneWidget);
  });
}
