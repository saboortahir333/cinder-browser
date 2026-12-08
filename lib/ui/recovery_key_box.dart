import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/vault_crypto.dart';

/// Shows a recovery key the way it is meant to be written down: whole groups
/// of four, [VaultCrypto.recoveryKeyLines] to a line, in a monospace font.
///
/// A 256-bit key is 13 groups (about 64 characters), longer than a dialog is
/// wide, so letting it wrap by itself would split groups across lines and make
/// it easy to copy down wrongly. The text is selectable; copying through the
/// separate Copy button puts the single dashed line on the clipboard, and
/// spaces or line breaks are ignored when a key is typed back in.
class RecoveryKeyBox extends StatelessWidget {
  const RecoveryKeyBox({
    required this.recoveryKey,
    required this.palette,
    super.key,
  });

  final String recoveryKey;
  final BrowserPalette palette;

  @override
  Widget build(BuildContext context) {
    final lines = VaultCrypto.recoveryKeyLines(recoveryKey);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.chrome,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.soft),
      ),
      child: Semantics(
        label: 'Recovery key, ${lines.length} lines',
        child: SelectableText(
          lines.join('\n'),
          style: TextStyle(
            color: palette.ink,
            fontSize: 16,
            height: 1.5,
            fontFamily: 'Consolas',
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}
