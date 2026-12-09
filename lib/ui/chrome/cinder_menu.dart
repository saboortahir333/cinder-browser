import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/ui/chrome/panels.dart';

/// The two looks of a [showCinderMenu] menu.
enum CinderMenuStyle {
  /// The ☰ panel look, themed by the palette.
  panel,

  /// A dark translucent surface with light text, for use over wallpaper cards.
  glass,
}

/// One line of a menu: an item or a divider.
sealed class CinderMenuEntry<T> {
  const CinderMenuEntry();
}

class CinderMenuItem<T> extends CinderMenuEntry<T> {
  const CinderMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.leading,
    this.shortcut,
    this.checked,
    this.destructive = false,
    this.enabled = true,
  });

  /// What the menu returns when this item is picked.
  final T value;
  final String label;
  final IconData? icon;

  /// Shown instead of [icon], for example an extension's own icon.
  final Widget? leading;

  /// Hint shown at the right, such as `Ctrl+T`.
  final String? shortcut;

  /// Non-null for a check item; a check mark shows when true.
  final bool? checked;

  /// Delete/remove style (red).
  final bool destructive;
  final bool enabled;
}

class CinderMenuDivider<T> extends CinderMenuEntry<T> {
  const CinderMenuDivider();
}

/// The rectangle of the widget behind [context], in window coordinates.
Rect anchorRectOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The menu that is open right now; a new one replaces it.
Route<dynamic>? _openMenu;

const double _rowHeight = 36;
const double _dividerHeight = 9;
const double _verticalPadding = 8;
const double _edge = 8;

/// Opens a menu and returns the picked item's value (null when it was closed).
///
/// Give exactly one of [anchor] (a rectangle in window coordinates; the menu
/// opens under it, or above it when there is no room) or [at] (a point, for
/// right-click menus; the menu opens at it and flips to stay inside the window).
/// The menu never leaves the window and scrolls when it is taller than it.
/// Closes on a click outside, Esc or a pick; Up/Down/Home/End move, Enter and
/// Space pick. Opening a menu closes the one that is open.
Future<T?> showCinderMenu<T>(
  BuildContext context, {
  required List<CinderMenuEntry<T>> entries,
  BrowserPalette? palette,
  CinderMenuStyle style = CinderMenuStyle.panel,
  Rect? anchor,
  Offset? at,
  bool alignRight = false,
  double width = 240,
  String label = 'Menu',
}) {
  assert((anchor == null) != (at == null), 'Give exactly one of anchor or at.');
  final p = palette ?? kPalettes.first;
  final glass = style == CinderMenuStyle.glass;
  final reduce = MediaQuery.of(context).disableAnimations;

  final previous = _openMenu;
  if (previous != null && previous.isActive) previous.navigator?.removeRoute(previous);

  final itemCount = entries.whereType<CinderMenuItem<T>>().length;
  final dividerCount = entries.length - itemCount;
  final wanted = itemCount * _rowHeight + dividerCount * _dividerHeight + _verticalPadding;

  final route = RawDialogRoute<T>(
    barrierDismissible: true,
    barrierLabel: 'Close $label',
    barrierColor: Colors.transparent,
    transitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 130),
    pageBuilder: (ctx, _, _) {
      final size = MediaQuery.of(ctx).size;
      final w = width < size.width - 2 * _edge ? width : (size.width - 2 * _edge).clamp(0.0, double.infinity);
      final maxH = (size.height - 2 * _edge).clamp(0.0, double.infinity);
      final h = wanted < maxH ? wanted : maxH;

      double left;
      double top;
      if (anchor != null) {
        left = alignRight ? anchor.right - w : anchor.left;
        top = anchor.bottom + 6;
        if (top + h > size.height - _edge && anchor.top - 6 - h >= _edge) top = anchor.top - 6 - h;
      } else {
        left = at!.dx;
        top = at.dy;
        if (left + w > size.width - _edge) left = at.dx - w;
        if (top + h > size.height - _edge) top = at.dy - h;
      }
      left = left.clamp(_edge, (size.width - w - _edge).clamp(_edge, double.infinity));
      top = top.clamp(_edge, (size.height - h - _edge).clamp(_edge, double.infinity));

      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: w,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Semantics(
                scopesRoute: true,
                explicitChildNodes: true,
                label: label,
                child: _MenuKeys(
                  child: PanelSurface(
                    palette: p,
                    glass: glass,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: _verticalPadding / 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: _rows<T>(ctx, entries, p, glass),
                      ),
                    ),
                  ),
                ),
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

  _openMenu = route;
  final result = Navigator.of(context, rootNavigator: true).push<T>(route);
  route.completed.whenComplete(() {
    if (identical(_openMenu, route)) _openMenu = null;
  });
  return result;
}

List<Widget> _rows<T>(BuildContext ctx, List<CinderMenuEntry<T>> entries, BrowserPalette p, bool glass) {
  final rows = <Widget>[];
  var firstEnabledSeen = false;
  for (final e in entries) {
    switch (e) {
      case CinderMenuDivider<T>():
        rows.add(glass
            ? Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                color: Colors.white.withValues(alpha: 0.14),
              )
            : PanelDivider(p));
      case CinderMenuItem<T>():
        final first = e.enabled && !firstEnabledSeen;
        if (e.enabled) firstEnabledSeen = true;
        rows.add(PanelRow(
          palette: p,
          glass: glass,
          label: e.label,
          icon: e.icon,
          leading: e.leading,
          shortcut: e.shortcut,
          checked: e.checked,
          destructive: e.destructive,
          autofocus: first,
          onTap: e.enabled ? () => Navigator.of(ctx).pop(e.value) : null,
        ));
    }
  }
  return rows;
}

/// Esc closes; Up/Down move focus between rows (wrapping); Home/End jump.
class _MenuKeys extends StatelessWidget {
  const _MenuKeys({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    List<FocusNode> rows() => FocusScope.of(context).traversalDescendants.where((n) => n.canRequestFocus).toList();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => FocusScope.of(context).nextFocus(),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => FocusScope.of(context).previousFocus(),
        const SingleActivator(LogicalKeyboardKey.home): () {
          final r = rows();
          if (r.isNotEmpty) r.first.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.end): () {
          final r = rows();
          if (r.isNotEmpty) r.last.requestFocus();
        },
      },
      child: child,
    );
  }
}

/// An icon button that opens a [showCinderMenu] menu under itself; a drop-in
/// for `PopupMenuButton`.
class CinderMenuButton<T> extends StatelessWidget {
  const CinderMenuButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.entries,
    required this.onSelected,
    this.palette,
    this.style = CinderMenuStyle.panel,
    this.alignRight = true,
  });

  final Widget icon;
  final String tooltip;

  /// Built each time the menu opens, so labels can follow current state.
  final List<CinderMenuEntry<T>> Function() entries;
  final void Function(T value) onSelected;
  final BrowserPalette? palette;
  final CinderMenuStyle style;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (ctx) => IconButton(
        tooltip: tooltip,
        icon: icon,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        splashRadius: 18,
        onPressed: () async {
          final value = await showCinderMenu<T>(
            ctx,
            anchor: anchorRectOf(ctx),
            entries: entries(),
            palette: palette,
            style: style,
            alignRight: alignRight,
            label: tooltip,
          );
          if (value != null) onSelected(value);
        },
      ),
    );
  }
}
