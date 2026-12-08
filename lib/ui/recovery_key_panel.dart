import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/recovery_key_box.dart';

/// Shows a recovery key once and makes the user confirm they saved it before
/// anything continues. Used both when a vault is first created and when a
/// recovery key is replaced.
///
/// [onConfirm] runs when the user presses the confirm button (which is only
/// enabled after they tick "I have saved my recovery key"). It returns `null`
/// when everything worked, or a message to show; on a message the panel stays
/// open and the user can try again or [onCancel]. When it returns `null`,
/// [onDone] is called and the panel is expected to go away. If the key was
/// copied, the clipboard is cleared first so the key is not left lying there.
class RecoveryKeyPanel extends StatefulWidget {
  const RecoveryKeyPanel({
    required this.recoveryKey,
    required this.palette,
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.onConfirm,
    required this.onDone,
    this.onCancel,
    super.key,
  });

  final String recoveryKey;
  final BrowserPalette palette;
  final String title;
  final String body;
  final String confirmLabel;
  final Future<String?> Function() onConfirm;
  final VoidCallback onDone;

  /// When given, a Cancel button is shown.
  final VoidCallback? onCancel;

  @override
  State<RecoveryKeyPanel> createState() => _RecoveryKeyPanelState();
}

class _RecoveryKeyPanelState extends State<RecoveryKeyPanel> {
  bool _saved = false;
  bool _copied = false;
  bool _busy = false;
  String? _error;

  BrowserPalette get _p => widget.palette;

  Future<void> _confirm() async {
    if (_busy || !_saved) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? problem;
    try {
      problem = await widget.onConfirm();
    } catch (_) {
      problem = 'Something went wrong. Please try again.';
    }
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _error = problem;
      });
      return;
    }
    // Do not leave the recovery key on the clipboard.
    if (_copied) {
      _copied = false;
      await Clipboard.setData(const ClipboardData(text: ''));
    }
    if (!mounted) return;
    widget.onDone();
    // Normally onDone removes this panel. If it does not, do not leave it
    // stuck showing a spinner.
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            widget.title,
            style: TextStyle(
              color: _p.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          widget.body,
          style: TextStyle(color: _p.muted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 16),
        RecoveryKeyBox(recoveryKey: widget.recoveryKey, palette: _p),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
              onPressed: () {
                _copied = true;
                Clipboard.setData(ClipboardData(text: widget.recoveryKey));
              },
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _saved,
          onChanged: _busy
              ? null
              : (v) => setState(() => _saved = v ?? false),
          title: Text(
            'I have saved my recovery key',
            style: TextStyle(color: _p.ink),
          ),
        ),
        // A Wrap, not a Row: with a long label, a narrow window or large text
        // the buttons drop to a second line instead of overflowing.
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: _saved && !_busy ? _confirm : null,
              child: Text(widget.confirmLabel),
            ),
            if (widget.onCancel != null)
              TextButton(
                onPressed: _busy ? null : widget.onCancel,
                child: const Text('Cancel'),
              ),
            if (_busy)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _p.accent,
                ),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
        ],
      ],
    );
  }
}
