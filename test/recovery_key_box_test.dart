import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/vault_crypto.dart';
import 'package:saboor_browser/ui/recovery_key_box.dart';

void main() {
  // Synthetic keys in the written format: 13 groups (256 bits) and 8 (160).
  const key256 =
      'MN6P-GQQ7-HPVK-34CG-C7G3-S0H6-1G13-XGR4-0123-4567-89AB-CDEF-0G0G';
  const key160 = 'MN6P-GQQ7-HPVK-34CG-C7G3-S0H6-1G13-XGR4';

  // The recovery dialog is at most 460 wide, with 24 padding each side and 14
  // inside the box: 384 for the text.
  Widget host(
    String key, {
    double width = 384,
    double textScale = 1,
    BrowserPalette palette = kPrivatePalette,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: RecoveryKeyBox(recoveryKey: key, palette: palette),
          ),
        ),
      ),
    ),
  );

  String shown(WidgetTester tester) =>
      tester.widget<SelectableText>(find.byType(SelectableText)).data!;

  testWidgets('a 256-bit key is shown in four lines of whole groups', (t) async {
    await t.pumpWidget(host(key256));
    final lines = shown(t).split('\n');
    expect(lines, hasLength(4));
    expect(lines.first, 'MN6P-GQQ7-HPVK-34CG');
    expect(lines.last, '0G0G');
    expect(t.takeException(), isNull);
  });

  testWidgets('a 160-bit key from an older vault is shown in two lines', (t) async {
    await t.pumpWidget(host(key160));
    expect(shown(t).split('\n'), hasLength(2));
  });

  testWidgets('nothing is lost or reordered', (t) async {
    await t.pumpWidget(host(key256));
    expect(shown(t).replaceAll('\n', '-'), key256);
  });

  testWidgets('every line stays on one line in a dialog-width box', (t) async {
    // Test fonts are wider than Consolas, so fitting here means it fits there.
    await t.pumpWidget(host('MN6P-GQQ7-HPVK-34CG'));
    final oneLine = t.getSize(find.byType(SelectableText)).height;
    await t.pumpWidget(host(key256));
    final four = t.getSize(find.byType(SelectableText)).height;
    expect(four, oneLine * 4, reason: 'no line wrapped inside a group');
  });

  testWidgets('does not overflow when narrow or at large text sizes', (t) async {
    for (final scale in [1.0, 1.6, 2.0]) {
      for (final width in [384.0, 300.0, 220.0]) {
        await t.pumpWidget(host(key256, width: width, textScale: scale));
        expect(t.takeException(), isNull, reason: '$width wide at ${scale}x');
      }
    }
  });

  testWidgets('works in every palette', (t) async {
    for (final p in [
      kPrivatePalette,
      kHighContrastDarkPalette,
      kHighContrastLightPalette,
    ]) {
      await t.pumpWidget(host(key256, palette: p));
      expect(t.takeException(), isNull);
      expect(find.byType(RecoveryKeyBox), findsOneWidget);
    }
  });

  testWidgets('is announced as a recovery key with its line count', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(host(key256));
    expect(find.bySemanticsLabel('Recovery key, 4 lines'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a key typed back from the shown lines unlocks the vault', (t) async {
    // The lines on screen, copied by hand or by selection, must be accepted
    // as they are.
    final s = await t.runAsync(
      () => VaultCrypto.createVault(
        userId: 'u',
        passphrase: 'correct horse battery staple',
        params: const KdfParams(memoryKib: 19456, iterations: 2, parallelism: 1),
      ),
    );
    await t.pumpWidget(host(s!.recoveryKey));
    final copied = shown(t); // dashes within a line, newlines between lines
    final mk = await t.runAsync(
      () => VaultCrypto.unlockWithRecoveryKey(
        userId: 'u',
        recoveryKey: copied,
        bundle: s.bundle,
      ),
    );
    expect(mk, s.masterKey);
  });
}
