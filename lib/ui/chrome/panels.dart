import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/security/cookie_summary.dart';
import 'package:saboor_browser/security/protection_state.dart';
import 'package:saboor_browser/security/site_permissions.dart';
import 'package:saboor_browser/ui/brand/ash_mascot.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/ui/site_permissions_ui.dart' show permissionIcon, hostLabel;

/// Destructive item colour on the dark glass menu (readable on its hover tint too).
const Color kGlassDestructive = Color(0xFFFFA8A0);

/// Surface colour of popover panels: one step above the toolbar.
Color panelColor(BrowserPalette p) =>
    p.isDark ? Color.lerp(p.chrome, Colors.white, 0.05)! : Color.lerp(p.chrome, Colors.white, 0.65)!;

/// Text/icon colour of a destructive menu item (delete, remove): a deep red on
/// light themes and a lighter red on dark ones, both readable on [panelColor].
Color destructiveColor(BrowserPalette p) =>
    p.isDark ? const Color(0xFFFF8A80) : const Color(0xFFB42318);

/// Gradient used on the "on guard" and promo cards. Always dark enough for
/// white text (checked for every theme in the tests).
LinearGradient guardGradient(BrowserPalette p) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color.lerp(p.accent, const Color(0xFF2A1250), 0.7)!,
    Color.lerp(p.accent, Colors.black, 0.5)!,
  ],
);

/// Opens a Firefox-style popover under [anchor] (global coordinates).
///
/// Closes on a click outside, on Esc, and when [builder]'s content pops the
/// route. The panel never leaves the window: it is clamped to the screen.
Future<T?> showAnchoredPanel<T>(
  BuildContext context, {
  required Rect anchor,
  required BrowserPalette palette,
  required WidgetBuilder builder,
  double width = 360,
  bool alignRight = false,
  String label = 'Panel',
}) {
  final reduce = MediaQuery.of(context).disableAnimations;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close $label',
    barrierColor: Colors.transparent,
    transitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 130),
    pageBuilder: (ctx, _, _) {
      final size = MediaQuery.of(ctx).size;
      // Never wider than the window, never off its edges (even a tiny one).
      final w = width < size.width - 16 ? width : (size.width - 16).clamp(0.0, double.infinity);
      var left = alignRight ? anchor.right - w : anchor.left;
      left = left.clamp(8.0, (size.width - w - 8).clamp(8.0, double.infinity));
      final top = anchor.bottom + 6;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: w,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (size.height - top - 10).clamp(120.0, 1200.0)),
              child: Semantics(
                scopesRoute: true,
                explicitChildNodes: true,
                label: label,
                child: PanelSurface(palette: palette, child: Builder(builder: builder)),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          alignment: alignRight ? Alignment.topRight : Alignment.topLeft,
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The rounded surface of a popover panel or menu.
///
/// [glass] is the dark translucent look used over wallpaper cards: a fixed dark
/// gradient with a hairline white border. No backdrop blur (see
/// docs/performance.md); the fill is 95 % opaque, which reads the same.
class PanelSurface extends StatelessWidget {
  const PanelSurface({super.key, required this.palette, required this.child, this.glass = false});

  final BrowserPalette palette;
  final Widget child;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    if (glass) {
      return Material(
        color: const Color(0xF2181820),
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.6),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xF2202028), Color(0xF2181820)],
            ),
          ),
          child: SingleChildScrollView(child: child),
        ),
      );
    }
    return Material(
      color: panelColor(p),
      // Rounded-rectangle shadow only (cheap); the costly case is a concave path.
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: p.isDark ? 0.7 : 0.35),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.divider.withValues(alpha: p.isDark ? 0.7 : 0.9)),
      ),
      child: SingleChildScrollView(child: child),
    );
  }
}

/// One tappable line in a panel: icon, label, optional shortcut/value/chevron.
class PanelRow extends StatefulWidget {
  const PanelRow({
    super.key,
    required this.palette,
    required this.label,
    required this.onTap,
    this.icon,
    this.shortcut,
    this.value,
    this.chevron = false,
    this.expanded,
    this.indented = false,
    this.autofocus = false,
    this.semanticsLabel,
    this.destructive = false,
    this.checked,
    this.glass = false,
    this.leading,
  });

  final BrowserPalette palette;
  final String label;
  final VoidCallback? onTap;

  /// Shown in place of [icon] (for example an extension's own icon).
  final Widget? leading;

  /// Delete/remove style: the label and icon use [destructiveColor].
  final bool destructive;

  /// Non-null on a check item: a check mark shows at the right when true.
  final bool? checked;

  /// Light text and a white hover tint, for the dark glass surface.
  final bool glass;
  final IconData? icon;
  final String? shortcut;
  final String? value;
  final bool chevron;

  /// Non-null on a row that expands in place (the chevron points down when open).
  final bool? expanded;
  final bool indented;
  final bool autofocus;
  final String? semanticsLabel;

  @override
  State<PanelRow> createState() => _PanelRowState();
}

class _PanelRowState extends State<PanelRow> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final enabled = widget.onTap != null;
    final highlighted = enabled && (_hover || _focus);
    final trailing = widget.shortcut ?? widget.value;
    final glass = widget.glass;
    final ink = glass ? const Color(0xF2FFFFFF) : p.ink;
    final muted = glass ? const Color(0xB3FFFFFF) : p.muted;
    final fg = !enabled
        ? muted
        : (widget.destructive ? (glass ? kGlassDestructive : destructiveColor(p)) : ink);
    return Semantics(
      button: true,
      enabled: enabled,
      checked: widget.checked,
      expanded: widget.expanded,
      label: widget.semanticsLabel ?? (trailing == null ? widget.label : '${widget.label}, $trailing'),
      excludeSemantics: true,
      child: FocusableActionDetector(
        autofocus: widget.autofocus,
        enabled: enabled,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap?.call();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            height: 36,
            margin: EdgeInsets.only(left: widget.indented ? 22 : 6, right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: highlighted ? (glass ? Colors.white.withValues(alpha: 0.14) : p.hover) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              // Always the same width so focusing never shifts the content.
              border: Border.all(
                color: _focus ? (glass ? Colors.white : p.accent) : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 12),
                ] else if (widget.icon != null) ...[
                  Icon(widget.icon, size: 18, color: fg),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(trailing, style: TextStyle(color: muted, fontSize: 12)),
                  ),
                if (widget.checked == true)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(Icons.check_rounded, size: 18, color: glass ? Colors.white : p.accent),
                  ),
                if (widget.chevron)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      widget.expanded == true ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                      size: 18,
                      color: muted,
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

class PanelDivider extends StatelessWidget {
  const PanelDivider(this.palette, {super.key});

  final BrowserPalette palette;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
    child: Divider(height: 1, thickness: 1, color: palette.divider.withValues(alpha: 0.6)),
  );
}

/// Dark gradient card with Ash peeking in from the right, as Firefox shows its
/// fox in the menu. [title]/[body] are real, honest status text.
class MascotCard extends StatelessWidget {
  const MascotCard({
    super.key,
    required this.palette,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    this.onClose,
    this.margin = const EdgeInsets.fromLTRB(10, 10, 10, 8),
    this.mascotHeight = 96,
  });

  final BrowserPalette palette;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onClose;
  final EdgeInsets margin;

  /// Height of Ash; the card is at least this tall so Ash shows in full.
  final double mascotHeight;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    const white = Colors.white;
    return Container(
      margin: margin,
      // Tall enough for Ash to show in full, even with a short message.
      constraints: BoxConstraints(minHeight: mascotHeight),
      decoration: BoxDecoration(
        gradient: guardGradient(p),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -mascotHeight * 0.15,
            bottom: -mascotHeight * 0.1,
            child: ExcludeSemantics(child: AshMascot(height: mascotHeight)),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, 12, onClose != null ? 34 : 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    // Leave room for Ash on the right.
                    padding: EdgeInsets.only(right: mascotHeight * 0.72),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(color: white, fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          body,
                          style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 12, height: 1.35),
                        ),
                        if (action != null) ...[
                          const SizedBox(height: 10),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: white,
                              foregroundColor: const Color(0xFF1B0E36),
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              // From the theme: a bare TextStyle would lose the app font.
                              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: onAction,
                            child: Text(action!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (onClose != null)
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: 'Dismiss',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                color: white,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Main menu
// ---------------------------------------------------------------------------

sealed class MenuEntry {
  const MenuEntry();
}

class MenuAction extends MenuEntry {
  const MenuAction(
    this.id,
    this.icon,
    this.label, {
    this.shortcut,
    this.value,
    this.chevron = false,
    this.expanded,
    this.sub = false,
  });

  final String id;
  final IconData icon;
  final String label;
  final String? shortcut;
  final String? value;
  final bool chevron;

  /// For a row that opens a section in place: whether it is open now.
  final bool? expanded;

  /// An item inside an opened section (indented).
  final bool sub;
}

class MenuSeparator extends MenuEntry {
  const MenuSeparator();
}

class MenuZoom extends MenuEntry {
  const MenuZoom();
}

/// The ☰ panel: optional promo card, account row, then grouped actions.
class MenuPanel extends StatelessWidget {
  const MenuPanel({
    super.key,
    required this.palette,
    required this.entries,
    required this.onSelect,
    required this.zoomLabel,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onZoomReset,
    required this.accountTitle,
    required this.accountSubtitle,
    required this.onAccount,
    this.signInLabel,
    this.promo,
  });

  final BrowserPalette palette;
  final List<MenuEntry> entries;
  final void Function(String id) onSelect;
  final String zoomLabel;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomReset;
  final String accountTitle;
  final String accountSubtitle;
  final VoidCallback? onAccount;
  final String? signInLabel;
  final Widget? promo;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    var first = true;
    final rows = <Widget>[];
    for (final e in entries) {
      switch (e) {
        case MenuAction():
          rows.add(PanelRow(
            palette: p,
            label: e.label,
            icon: e.icon,
            shortcut: e.shortcut,
            value: e.value,
            chevron: e.chevron,
            expanded: e.expanded,
            indented: e.sub,
            autofocus: first && promo == null,
            onTap: () => onSelect(e.id),
          ));
          first = false;
        case MenuSeparator():
          rows.add(PanelDivider(p));
        case MenuZoom():
          rows.add(_ZoomRow(
            palette: p,
            label: zoomLabel,
            onMinus: onZoomOut,
            onPlus: onZoomIn,
            onReset: onZoomReset,
          ));
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?promo,
        if (onAccount != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 6),
            child: Row(
              children: [
                Icon(Icons.cloud_sync_outlined, size: 20, color: p.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(accountTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.ink, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      if (accountSubtitle.isNotEmpty)
                        Text(accountSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.muted, fontSize: 11.5)),
                    ],
                  ),
                ),
                if (signInLabel != null)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.ink,
                      side: BorderSide(color: p.ink.withValues(alpha: 0.7)),
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: onAccount,
                    child: Text(signInLabel!),
                  )
                else
                  IconButton(
                    tooltip: 'Account',
                    onPressed: onAccount,
                    icon: Icon(Icons.chevron_right_rounded, color: p.muted),
                  ),
              ],
            ),
          ),
        if (onAccount != null) PanelDivider(p),
        Padding(padding: const EdgeInsets.only(bottom: 6), child: Column(children: rows)),
      ],
    );
  }
}

class _ZoomRow extends StatelessWidget {
  const _ZoomRow({
    required this.palette,
    required this.label,
    required this.onMinus,
    required this.onPlus,
    required this.onReset,
  });

  final BrowserPalette palette;
  final String label;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    Widget btn(IconData icon, String tip, VoidCallback f) => IconButton(
      tooltip: tip,
      onPressed: f,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      color: p.ink,
      icon: Icon(icon),
    );
    return Container(
      height: 38,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.only(left: 10, right: 4),
      child: Row(
        children: [
          Icon(Icons.zoom_in_rounded, size: 18, color: p.ink),
          const SizedBox(width: 12),
          Expanded(child: Text('Zoom', style: TextStyle(color: p.ink, fontSize: 13.5, fontWeight: FontWeight.w500))),
          btn(Icons.remove_rounded, 'Zoom out (Ctrl+-)', onMinus),
          Tooltip(
            message: 'Reset zoom (Ctrl+0)',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onReset,
              child: SizedBox(
                width: 48,
                height: 28,
                child: Center(child: Text(label, style: TextStyle(color: p.ink, fontSize: 12.5))),
              ),
            ),
          ),
          btn(Icons.add_rounded, 'Zoom in (Ctrl++)', onPlus),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Site information (lock icon)
// ---------------------------------------------------------------------------

/// The icon the lock slot shows for a connection (address bar and panel).
IconData connectionIcon(ConnectionKind kind) => switch (kind) {
  ConnectionKind.secure || ConnectionKind.checking => Icons.lock_outline_rounded,
  ConnectionKind.notFullySecure || ConnectionKind.insecureHttp => Icons.warning_amber_rounded,
  ConnectionKind.certificateError => Icons.gpp_bad_outlined,
  ConnectionKind.unverified => Icons.info_outline_rounded,
  ConnectionKind.internal => Icons.lock_outline_rounded,
  ConnectionKind.none => Icons.search_rounded,
};

/// The colour for a connection's icon and label: amber for "weaker than it
/// should be", red for a connection the engine does not trust.
Color? connectionColor(ConnectionKind kind) => switch (kind) {
  ConnectionKind.notFullySecure || ConnectionKind.insecureHttp => const Color(0xFFE08A1E),
  ConnectionKind.certificateError => const Color(0xFFD64545),
  _ => null,
};

String _date(DateTime? d) {
  if (d == null) return '';
  final l = d.toLocal();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
}

class SiteInfoPanel extends StatefulWidget {
  const SiteInfoPanel({
    super.key,
    required this.palette,
    required this.origin,
    required this.view,
    this.certificate,
    this.onViewCertificate,
    this.cookies,
    required this.shieldsOn,
    required this.onShieldsChanged,
    required this.blockedCount,
    required this.trackersEnabled,
    required this.filterConnected,
    required this.store,
    required this.onClearData,
    required this.onPrivacySettings,
    required this.onAllPermissions,
  });

  final BrowserPalette palette;
  final String origin;

  /// What the lock says, from the engine's report (see [connectionView]).
  final ConnectionView view;

  /// The engine's TLS and certificate facts for this page, if it reported any.
  final CertificateSecurityState? certificate;

  /// Opens the certificate viewer. Null hides the row.
  final VoidCallback? onViewCertificate;

  /// The site's cookies, read from the engine when the panel opened. Held in
  /// memory for the life of the panel only. Null hides the row.
  final Future<CookieSummary?>? cookies;
  final bool shieldsOn;
  final ValueChanged<bool> onShieldsChanged;
  final int blockedCount;

  /// Tracker blocking is switched on for all sites (Privacy and security).
  final bool trackersEnabled;

  /// Whether the request filter that does the blocking is attached to the
  /// engine right now. The panel never claims protection without it.
  final ValueListenable<bool> filterConnected;
  final SitePermissionStore store;
  final VoidCallback onClearData;
  final VoidCallback onPrivacySettings;
  final VoidCallback onAllPermissions;

  @override
  State<SiteInfoPanel> createState() => _SiteInfoPanelState();
}

class _SiteInfoPanelState extends State<SiteInfoPanel> {
  // A connection with a problem opens with its reasons showing.
  late bool _detail = widget.view.isWarning;
  bool _perms = false;
  late bool _shields = widget.shieldsOn;

  @override
  void didUpdateWidget(SiteInfoPanel old) {
    super.didUpdateWidget(old);
    // The engine's report can arrive after the panel opened: a problem in it
    // must not stay folded away.
    if (widget.view.isWarning && !old.view.isWarning) _detail = true;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final host = hostLabel(widget.origin);
    final view = widget.view;
    final connLabel = view.label;
    final connColor = connectionColor(view.kind) ?? p.ink;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: favicon + site, and the connection toggle.
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
          child: Row(
            children: [
              SiteGlyph(host: Uri.tryParse(widget.origin)?.host ?? host, size: 18, radius: 5),
              const SizedBox(width: 8),
              // Both halves can shrink: a long host and a long status
              // ("Connection not confirmed") share the row without overflowing.
              Expanded(
                flex: 2,
                child: Text(
                  host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.ink, fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              Flexible(
                flex: 3,
                child: Semantics(
                  button: true,
                  label: '$connLabel. ${_detail ? 'Hide' : 'Show'} details',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _detail = !_detail),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(connectionIcon(view.kind), size: 16, color: connColor),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              connLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: connColor, fontSize: 12.5),
                            ),
                          ),
                          Icon(
                            _detail ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                            size: 18,
                            color: p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_detail) _connectionDetail(p, view),
        if (view.kind != ConnectionKind.internal) ...[
          ValueListenableBuilder<bool>(
            valueListenable: widget.filterConnected,
            builder: (context, connected, _) {
              final state = protectionState(
                trackersEnabled: widget.trackersEnabled,
                siteEnabled: _shields,
                filterConnected: connected,
              );
              final n = widget.blockedCount;
              final (cardTitle, cardBody) = switch (state) {
                ProtectionState.active => (
                  'Cinder is on guard',
                  n > 0
                      ? 'You’re protected. $n tracker${n == 1 ? '' : 's'} blocked on this site since Cinder started.'
                      : 'You’re protected. If we spot something, we’ll let you know.',
                ),
                ProtectionState.siteOff => (
                  'Protections are off here',
                  'Tracker blocking and the deceptive-site check are paused for this site.',
                ),
                ProtectionState.globalOff => (
                  'Tracker blocking is off',
                  'It is turned off for all sites in Privacy and security, so this page is not being filtered.',
                ),
                ProtectionState.unavailable => (
                  'Protection is not running',
                  'Cinder could not attach its request filter, so this page is loading without tracker blocking. It keeps trying.',
                ),
              };
              final (rowTitle, rowBody) = switch (state) {
                ProtectionState.active => (
                  'Tracker and ad blocking is on',
                  'If something looks broken on this site, try turning off protections.',
                ),
                ProtectionState.siteOff => (
                  'Tracker and ad blocking is off',
                  'Turn the switch on to protect this site again.',
                ),
                ProtectionState.globalOff => (
                  'Tracker and ad blocking is off',
                  'Turn it on for every site in Privacy settings.',
                ),
                ProtectionState.unavailable => (
                  'Tracker and ad blocking is unavailable',
                  'The switch is on for this site, but nothing is being blocked right now.',
                ),
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MascotCard(
                    palette: p,
                    margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    title: cardTitle,
                    body: cardBody,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rowTitle,
                                style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                rowBody,
                                style: TextStyle(color: p.muted, fontSize: 12, height: 1.35),
                              ),
                            ],
                          ),
                        ),
                        Semantics(
                          label: 'Tracker and ad blocking for this site',
                          child: Switch(
                            value: _shields,
                            onChanged: (v) {
                              setState(() => _shields = v);
                              widget.onShieldsChanged(v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          PanelDivider(p),
          ListenableBuilder(
            listenable: widget.store,
            builder: (context, _) {
              final custom = SitePermission.values
                  .where((x) => x != SitePermission.sensors && widget.store.decisionFor(widget.origin, x) != null)
                  .length;
              return Column(
                children: [
                  PanelRow(
                    palette: p,
                    label: 'Permissions',
                    value: custom == 0 ? 'Ask first' : '$custom changed',
                    chevron: true,
                    onTap: () => setState(() => _perms = !_perms),
                  ),
                  if (_perms)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
                      child: Column(
                        children: [
                          for (final perm in SitePermission.values.where((x) => x != SitePermission.sensors))
                            _PermissionLine(palette: p, store: widget.store, origin: widget.origin, permission: perm),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: widget.onAllPermissions,
                              child: const Text('All sites…'),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          if (widget.cookies != null) ...[
            PanelDivider(p),
            CookiesSection(palette: p, future: widget.cookies!),
          ],
          PanelDivider(p),
          PanelRow(
            palette: p,
            label: 'Clear cookies and site data',
            chevron: true,
            onTap: widget.onClearData,
          ),
          PanelDivider(p),
          PanelRow(
            palette: p,
            label: 'Privacy settings',
            onTap: widget.onPrivacySettings,
          ),
          const SizedBox(height: 6),
        ] else
          const SizedBox(height: 8),
      ],
    );
  }

  /// The expanded connection section: what the engine reported, in plain words.
  Widget _connectionDetail(BrowserPalette p, ConnectionView view) {
    final cert = widget.certificate;
    final muted = TextStyle(color: p.muted, fontSize: 12, height: 1.4);
    final ink = TextStyle(color: p.ink, fontSize: 12, height: 1.4);
    final accent = connectionColor(view.kind) ?? p.muted;
    Widget fact(String name, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 92, child: Text(name, style: muted)),
                Expanded(child: Text(value, style: ink)),
              ],
            ),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(view.summary, style: muted),
          for (final reason in view.reasons)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Icon(Icons.circle, size: 5, color: accent),
                  ),
                  Expanded(child: Text(reason, style: ink)),
                ],
              ),
            ),
          if (cert != null) ...[
            const SizedBox(height: 8),
            fact('Issued to', cert.subjectName),
            fact(view.kind == ConnectionKind.certificateError ? 'Issued by' : 'Verified by', cert.issuer),
            fact('Valid until', _date(cert.validTo)),
            fact('Protocol', cert.protocol),
            fact('Encryption', cert.cipher),
            fact('Key exchange', cert.keyExchangeGroup.isNotEmpty ? cert.keyExchangeGroup : cert.keyExchange),
          ],
          if (cert != null && cert.chain.isNotEmpty && widget.onViewCertificate != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: widget.onViewCertificate, child: const Text('View certificate…')),
            ),
        ],
      ),
    );
  }
}

/// "Cookies: 3 in use", expandable to the cookie names, who set them and when
/// they end. Values are never read or shown.
class CookiesSection extends StatefulWidget {
  const CookiesSection({super.key, required this.palette, required this.future});

  final BrowserPalette palette;
  final Future<CookieSummary?> future;

  /// How many cookies the open list draws (the count is always complete).
  static const int shown = 30;

  @override
  State<CookiesSection> createState() => _CookiesSectionState();
}

class _CookiesSectionState extends State<CookiesSection> {
  bool _open = false;

  static String _value(AsyncSnapshot<CookieSummary?> s) {
    if (s.connectionState != ConnectionState.done) return '…';
    final c = s.data;
    if (c == null) return 'Unavailable';
    if (c.total == 0) return 'None';
    return '${c.total} in use';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return FutureBuilder<CookieSummary?>(
      future: widget.future,
      builder: (context, snap) {
        final c = snap.data;
        final canOpen = c != null && c.cookies.isNotEmpty;
        final muted = TextStyle(color: p.muted, fontSize: 11.5, height: 1.35);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelRow(
              palette: p,
              label: 'Cookies',
              value: _value(snap),
              chevron: canOpen,
              expanded: canOpen ? _open : null,
              onTap: canOpen ? () => setState(() => _open = !_open) : null,
            ),
            if (canOpen && _open)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final k in c.cookies.take(CookiesSection.shown))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              k.name.isEmpty ? '(no name)' : k.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.ink, fontSize: 12),
                            ),
                            Text(
                              [
                                k.domain,
                                k.session ? 'Session' : (k.expires == null ? 'Persistent' : 'Expires ${_date(k.expires)}'),
                                if (k.secure) 'Secure',
                                if (k.httpOnly) 'HTTP only',
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted,
                            ),
                          ],
                        ),
                      ),
                    if (c.total > CookiesSection.shown)
                      Text('and ${c.total - CookiesSection.shown} more', style: muted),
                    const SizedBox(height: 2),
                    Text(
                      'Cookies this site can send. Their contents are never read or kept by Cinder.',
                      style: muted,
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PermissionLine extends StatelessWidget {
  const _PermissionLine({
    required this.palette,
    required this.store,
    required this.origin,
    required this.permission,
  });

  final BrowserPalette palette;
  final SitePermissionStore store;
  final String origin;
  final SitePermission permission;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final d = store.decisionFor(origin, permission);
    return Row(
      children: [
        Icon(permissionIcon(permission), size: 17, color: p.muted),
        const SizedBox(width: 10),
        Expanded(child: Text(permission.label, style: TextStyle(color: p.ink, fontSize: 12.5))),
        Semantics(
          label: '${permission.label} permission',
          child: DropdownButton<SiteDecision?>(
            value: d,
            isDense: true,
            underline: const SizedBox.shrink(),
            dropdownColor: panelColor(p),
            style: TextStyle(color: p.ink, fontSize: 12.5),
            items: const [
              DropdownMenuItem(value: null, child: Text('Ask')),
              DropdownMenuItem(value: SiteDecision.allow, child: Text('Allow')),
              DropdownMenuItem(value: SiteDecision.block, child: Text('Block')),
            ],
            onChanged: (v) => v == null ? store.reset(origin, permission) : store.set(origin, permission, v),
          ),
        ),
      ],
    );
  }
}

