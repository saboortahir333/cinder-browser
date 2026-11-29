import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/suggestions.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/ui/chrome/panels.dart' show panelColor;

/// The drop-down under a login field: saved logins for this site (one click
/// fills them), or a strong generated password on a "new password" field.
///
/// It is drawn by the browser chrome, never inside the page, so the page
/// cannot read, restyle, cover or click it.
class LoginSuggestionPopup extends StatefulWidget {
  const LoginSuggestionPopup({
    super.key,
    required this.palette,
    required this.list,
    required this.pageOrigin,
    required this.width,
    required this.onPick,
    required this.onManage,
  });

  final BrowserPalette palette;
  final SuggestionList list;
  final String pageOrigin;
  final double width;
  final ValueChanged<SuggestionItem> onPick;
  final VoidCallback onManage;

  @override
  State<LoginSuggestionPopup> createState() => _LoginSuggestionPopupState();
}

class _LoginSuggestionPopupState extends State<LoginSuggestionPopup> {
  int _hover = -1;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final list = widget.list;
    return Semantics(
      label: 'Saved passwords',
      container: true,
      child: Material(
        color: panelColor(p),
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: p.isDark ? 0.7 : 0.35),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: p.divider.withValues(alpha: 0.9)),
        ),
        child: SizedBox(
          width: widget.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < list.items.length; i++) _row(p, list, i),
              Divider(height: 1, color: p.divider.withValues(alpha: 0.6)),
              _footer(p, list),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BrowserPalette p, SuggestionList list, int index) {
    final item = list.items[index];
    final highlighted = list.highlight == index || _hover == index;
    final (Widget leading, String title, String subtitle) = switch (item) {
      LoginSuggestion(:final entry) => (
        SiteGlyph(host: PasswordOrigin.hostOf(entry.origin), size: 24),
        entry.username.isEmpty ? 'No user name' : entry.username,
        PasswordOrigin.sameSite(entry.origin, widget.pageOrigin)
            ? '••••••••••'
            : '${PasswordOrigin.label(entry.origin)} · ••••••••',
      ),
      GeneratePasswordSuggestion() => (
        Icon(Icons.auto_fix_high_rounded, size: 22, color: p.accent),
        'Suggest strong password',
        'Cinder offers to save it in your encrypted vault',
      ),
    };
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = index),
      onExit: (_) => setState(() => _hover = -1),
      child: Semantics(
        button: true,
        selected: highlighted,
        label: item is LoginSuggestion
            ? 'Fill saved login $title'
            : 'Suggest a strong password',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onPick(item),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            color: highlighted ? p.hover : Colors.transparent,
            child: Row(
              children: [
                SizedBox(width: 26, child: Center(child: leading)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          fontStyle:
                              item is LoginSuggestion &&
                                  (item).entry.username.isEmpty
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(BrowserPalette p, SuggestionList list) {
    final more = list.hiddenLogins;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        button: true,
        label: 'Manage passwords',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onManage,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(Icons.key_rounded, size: 16, color: p.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    more > 0 ? 'Manage passwords… ($more more)' : 'Manage passwords…',
                    style: TextStyle(color: p.ink, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
