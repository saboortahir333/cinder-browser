import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/recovery_key_box.dart';
import 'package:saboor_browser/ui/recovery_key_panel.dart';

void main() {
  const key =
      'MN6P-GQQ7-HPVK-34CG-C7G3-S0H6-1G13-XGR4-0123-4567-89AB-CDEF-0G0G';

  // Everything the app put on the clipboard, in order.
  late List<String?> clipboard;

  setUp(() {
    clipboard = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String?);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> show(
    WidgetTester t, {
    Future<String?> Function()? onConfirm,
    VoidCallback? onDone,
    VoidCallback? onCancel,
    double width = 412,
    double textScale = 1,
    BrowserPalette palette = kPrivatePalette,
  }) => t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: SingleChildScrollView(
                child: RecoveryKeyPanel(
                  recoveryKey: key,
                  palette: palette,
                  title: 'Save your recovery key',
                  body: 'Body text.',
                  // The longest real label, the one that overflowed.
                  confirmLabel: 'Replace recovery key',
                  onConfirm: onConfirm ?? () async => null,
                  onDone: onDone ?? () {},
                  onCancel: onCancel,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Finder confirm() => find.widgetWithText(FilledButton, 'Replace recovery key');
  bool enabled(WidgetTester t) => t.widget<FilledButton>(confirm()).onPressed != null;

  Future<void> tick(WidgetTester t) async {
    await t.tap(find.byType(Checkbox));
    await t.pump();
  }

  testWidgets('shows the key, the title and the text', (t) async {
    await show(t);
    expect(find.text('Save your recovery key'), findsOneWidget);
    expect(find.text('Body text.'), findsOneWidget);
    expect(find.byType(RecoveryKeyBox), findsOneWidget);
    expect(find.text('I have saved my recovery key'), findsOneWidget);
  });

  testWidgets('cannot be confirmed until the user says they saved the key', (t) async {
    var asked = 0;
    await show(t, onConfirm: () async {
      asked++;
      return null;
    });
    expect(enabled(t), isFalse);
    await t.tap(confirm(), warnIfMissed: false);
    await t.pump();
    expect(asked, 0);

    await tick(t);
    expect(enabled(t), isTrue);
    await tick(t); // untick again
    expect(enabled(t), isFalse);
  });

  testWidgets('confirming asks once, then finishes', (t) async {
    var asked = 0;
    var done = 0;
    await show(
      t,
      onConfirm: () async {
        asked++;
        return null;
      },
      onDone: () => done++,
    );
    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(asked, 1);
    expect(done, 1);
  });

  testWidgets('a message from onConfirm is shown, nothing finishes, and it can be retried', (t) async {
    var asked = 0;
    var done = 0;
    await show(
      t,
      onConfirm: () async => ++asked == 1 ? 'Could not save the new key.' : null,
      onDone: () => done++,
    );
    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(find.text('Could not save the new key.'), findsOneWidget);
    expect(done, 0);
    expect(enabled(t), isTrue, reason: 'the user can try again');

    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(done, 1);
    expect(find.text('Could not save the new key.'), findsNothing);
  });

  testWidgets('an exception from onConfirm becomes a plain message', (t) async {
    var done = 0;
    await show(
      t,
      onConfirm: () async => throw StateError('boom'),
      onDone: () => done++,
    );
    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
    expect(done, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('a second tap while saving does not save twice', (t) async {
    final gate = Completer<String?>();
    var asked = 0;
    await show(t, onConfirm: () {
      asked++;
      return gate.future;
    });
    await tick(t);
    await t.tap(confirm());
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(enabled(t), isFalse);
    await t.tap(confirm(), warnIfMissed: false);
    await t.pump();
    expect(asked, 1);

    gate.complete(null);
    await t.pumpAndSettle();
    expect(asked, 1);
  });

  testWidgets('while saving the checkbox and Cancel are locked', (t) async {
    final gate = Completer<String?>();
    await show(t, onConfirm: () => gate.future, onCancel: () {});
    await tick(t);
    await t.tap(confirm());
    await t.pump();
    expect(t.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    expect(t.widget<TextButton>(find.widgetWithText(TextButton, 'Cancel')).onPressed, isNull);
    gate.complete(null);
    await t.pumpAndSettle();
  });

  testWidgets('Cancel only exists when asked for, and calls back', (t) async {
    await show(t);
    expect(find.text('Cancel'), findsNothing);

    var cancelled = 0;
    await show(t, onCancel: () => cancelled++);
    await t.tap(find.text('Cancel'));
    expect(cancelled, 1);
  });

  testWidgets('Copy puts the key on the clipboard; finishing clears it', (t) async {
    await show(t);
    await t.tap(find.text('Copy'));
    await t.pump();
    expect(clipboard, [key]);

    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(clipboard, [key, ''], reason: 'the key is not left lying around');
  });

  testWidgets('the clipboard is left alone when the key was never copied', (t) async {
    await show(t);
    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(clipboard, isEmpty);
  });

  testWidgets('the clipboard keeps the key if saving failed', (t) async {
    await show(t, onConfirm: () async => 'Could not save the new key.');
    await t.tap(find.text('Copy'));
    await tick(t);
    await t.tap(confirm());
    await t.pumpAndSettle();
    expect(clipboard, [key], reason: 'not cleared until it really finished');
  });

  testWidgets('does not overflow when narrow, large or in any palette', (t) async {
    for (final scale in [1.0, 1.6, 2.0]) {
      for (final width in [412.0, 300.0, 240.0]) {
        await show(t, width: width, textScale: scale, onCancel: () {});
        expect(t.takeException(), isNull, reason: '$width wide at ${scale}x');
      }
    }
    for (final p in [kPrivatePalette, kHighContrastDarkPalette, kHighContrastLightPalette]) {
      await show(t, palette: p, onCancel: () {});
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('removing the panel while saving does not crash', (t) async {
    final gate = Completer<String?>();
    await show(t, onConfirm: () => gate.future);
    await tick(t);
    await t.tap(confirm());
    await t.pump();
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    gate.complete(null);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
