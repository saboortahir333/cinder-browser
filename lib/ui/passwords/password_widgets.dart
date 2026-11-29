import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/passwords/password_generator.dart';
import 'package:saboor_browser/passwords/password_manager.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';

const Color kStrengthWeak = Color(0xFFD70022);
const Color kStrengthFair = Color(0xFFC45500);
const Color kStrengthGood = Color(0xFF3F7D00);
const Color kStrengthStrong = Color(0xFF006E4E);

Color strengthColor(PasswordStrength s) => switch (s) {
  PasswordStrength.weak => kStrengthWeak,
  PasswordStrength.fair => kStrengthFair,
  PasswordStrength.good => kStrengthGood,
  PasswordStrength.strong => kStrengthStrong,
};

String strengthLabel(PasswordStrength s) => switch (s) {
  PasswordStrength.weak => 'Weak',
  PasswordStrength.fair => 'Fair',
  PasswordStrength.good => 'Good',
  PasswordStrength.strong => 'Strong',
};

/// Four segments and a word, for the strength of [password].
class PasswordStrengthBar extends StatelessWidget {
  const PasswordStrengthBar({
    super.key,
    required this.palette,
    required this.password,
  });

  final BrowserPalette palette;
  final String password;

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox(height: 18);
    final result = PasswordStrengthMeter.evaluate(password);
    final color = strengthColor(result.strength);
    final filled = result.strength.index + 1;
    return Semantics(
      label: 'Password strength: ${strengthLabel(result.strength)}',
      excludeSemantics: true,
      child: SizedBox(
        height: 18,
        child: Row(
          children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
                  decoration: BoxDecoration(
                    color: i < filled ? color : palette.soft,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            const SizedBox(width: 10),
            SizedBox(
              width: 48,
              child: Text(
                strengthLabel(result.strength),
                style: TextStyle(color: palette.ink, fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A password text field with a show/hide eye.
class SecretTextField extends StatefulWidget {
  const SecretTextField({
    super.key,
    required this.palette,
    required this.controller,
    this.label = 'Password',
    this.onChanged,
    this.trailing = const [],
    this.autofocus = false,
    this.beforeShow,
  });

  final BrowserPalette palette;
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;
  final List<Widget> trailing;
  final bool autofocus;

  /// Asked before the password is revealed (Windows Hello); `false` keeps it
  /// hidden.
  final Future<bool> Function()? beforeShow;

  @override
  State<SecretTextField> createState() => _SecretTextFieldState();
}

class _SecretTextFieldState extends State<SecretTextField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return TextField(
      controller: widget.controller,
      obscureText: !_show,
      autofocus: widget.autofocus,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      contextMenuBuilder: null,
      onChanged: widget.onChanged,
      style: TextStyle(color: p.ink, fontSize: 14),
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: true,
        border: const OutlineInputBorder(),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: _show ? 'Hide password' : 'Show password',
              icon: Icon(
                _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                size: 18,
              ),
              onPressed: () async {
                if (!_show && widget.beforeShow != null) {
                  if (!await widget.beforeShow!()) return;
                }
                if (mounted) setState(() => _show = !_show);
              },
            ),
            ...widget.trailing,
          ],
        ),
      ),
    );
  }
}

/// "Generate a strong password" dialog; returns the password the user chose
/// with "Use password", or null.
Future<String?> showPasswordGenerator(
  BuildContext context, {
  required BrowserPalette palette,
  required PasswordManager manager,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _GeneratorDialog(palette: palette, manager: manager),
  );
}

class _GeneratorDialog extends StatefulWidget {
  const _GeneratorDialog({required this.palette, required this.manager});

  final BrowserPalette palette;
  final PasswordManager manager;

  @override
  State<_GeneratorDialog> createState() => _GeneratorDialogState();
}

class _GeneratorDialogState extends State<_GeneratorDialog> {
  GeneratorOptions _options = const GeneratorOptions();
  late String _password = widget.manager.generate(_options);

  void _regenerate([GeneratorOptions? next]) {
    final o = next ?? _options;
    if (!o.hasAnyClass) return;
    setState(() {
      _options = o;
      _password = widget.manager.generate(o);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    Widget toggle(String label, bool value, GeneratorOptions Function(bool) change) {
      return FilterChip(
        label: Text(label),
        selected: value,
        showCheckmark: true,
        onSelected: (v) => _regenerate(change(v)),
      );
    }

    return AlertDialog(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      title: Row(
        children: [
          Icon(Icons.auto_fix_high_rounded, color: p.accent),
          const SizedBox(width: 10),
          Text('Strong password', style: TextStyle(color: p.ink)),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.divider),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      _password,
                      style: TextStyle(
                        color: p.ink,
                        fontFamily: 'Consolas',
                        fontSize: 16,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Generate another',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _regenerate,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            PasswordStrengthBar(palette: p, password: _password),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('Length ${_options.length}', style: TextStyle(color: p.ink, fontSize: 13)),
                Expanded(
                  child: Slider(
                    min: GeneratorOptions.minLength.toDouble(),
                    max: 64,
                    divisions: 64 - GeneratorOptions.minLength,
                    value: _options.length.clamp(GeneratorOptions.minLength, 64).toDouble(),
                    onChanged: (v) => _regenerate(_options.copyWith(length: v.round())),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                toggle('a–z', _options.lower, (v) => _options.copyWith(lower: v)),
                toggle('A–Z', _options.upper, (v) => _options.copyWith(upper: v)),
                toggle('0–9', _options.digits, (v) => _options.copyWith(digits: v)),
                toggle('!@#', _options.symbols, (v) => _options.copyWith(symbols: v)),
                toggle('No look-alikes', _options.avoidAmbiguous, (v) => _options.copyWith(avoidAmbiguous: v)),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final ok = await widget.manager.clipboard.copy(_password);
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(context)
              ?..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Password copied. It is removed from the clipboard in 30 seconds.'
                        : 'Could not copy the password.',
                  ),
                ),
              );
          },
          child: const Text('Copy'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _password),
          child: const Text('Use password'),
        ),
      ],
    );
  }
}

/// A line with a label and value, used by the detail views.
class LabeledValue extends StatelessWidget {
  const LabeledValue({super.key, required this.palette, required this.label, required this.value});

  final BrowserPalette palette;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: palette.muted, fontSize: 11.5)),
        const SizedBox(height: 2),
        SelectableText(value, style: TextStyle(color: palette.ink, fontSize: 14)),
      ],
    );
  }
}

/// Copies plain text that is not a secret (a site name, a user name).
Future<void> copyPlain(String text) =>
    Clipboard.setData(ClipboardData(text: text));
