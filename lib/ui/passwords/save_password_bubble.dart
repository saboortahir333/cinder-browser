import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/passwords/login_flow.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/ui/chrome/panels.dart' show panelColor;
import 'package:saboor_browser/ui/passwords/password_widgets.dart';

/// "Save password?" / "Update password?" bubble, shown under the address bar
/// after a successful sign-in. It does not take the keyboard focus, so it can
/// never swallow what the user is typing into the page.
class SavePasswordBubble extends StatefulWidget {
  const SavePasswordBubble({
    super.key,
    required this.palette,
    required this.offer,
    required this.onSave,
    required this.onNever,
    required this.onDismiss,
  });

  final BrowserPalette palette;
  final SaveOffer offer;

  /// The user name and password as shown (the user may have edited them).
  final void Function(String username, String password) onSave;
  final VoidCallback onNever;
  final VoidCallback onDismiss;

  @override
  State<SavePasswordBubble> createState() => _SavePasswordBubbleState();
}

class _SavePasswordBubbleState extends State<SavePasswordBubble> {
  late final TextEditingController _user = TextEditingController(text: widget.offer.username);
  late final TextEditingController _pass = TextEditingController(text: widget.offer.password);

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final offer = widget.offer;
    final host = PasswordOrigin.hostOf(offer.origin);
    return FocusScope(
      canRequestFocus: true,
      child: Semantics(
        label: offer.isUpdate ? 'Update password' : 'Save password',
        container: true,
        liveRegion: true,
        child: Material(
          color: panelColor(p),
          elevation: 10,
          shadowColor: Colors.black.withValues(alpha: p.isDark ? 0.7 : 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: p.divider.withValues(alpha: 0.9)),
          ),
          child: SizedBox(
            width: 340,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SiteGlyph(host: host, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              offer.isUpdate ? 'Update password?' : 'Save password?',
                              style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              PasswordOrigin.label(offer.origin),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Not now',
                        iconSize: 18,
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onDismiss,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: TextField(
                      controller: _user,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: TextStyle(color: p.ink, fontSize: 14),
                      decoration: const InputDecoration(
                        labelText: 'User name',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: SecretTextField(
                      palette: p,
                      controller: _pass,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: PasswordStrengthBar(palette: p, password: _pass.text),
                  ),
                  if (offer.generated)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 4),
                      child: Text(
                        'Cinder generated this password.',
                        style: TextStyle(color: p.muted, fontSize: 11.5),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      // Takes the free room and gives way first when text is
                      // large (Windows text scaling), so Save never leaves
                      // the bubble.
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Tooltip(
                            message: 'Never offer to save passwords for this site',
                            child: TextButton(
                              onPressed: widget.onNever,
                              child: const Text(
                                'Never',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                      TextButton(onPressed: widget.onDismiss, child: const Text('Not now')),
                      const SizedBox(width: 4),
                      FilledButton(
                        onPressed: _pass.text.isEmpty
                            ? null
                            : () => widget.onSave(_user.text.trim(), _pass.text),
                        child: Text(offer.isUpdate ? 'Update' : 'Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
