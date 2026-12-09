import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/services/favicon_service.dart';

/// Colour roles for the browser chrome, derived from a [BrowserPalette] so
/// every theme (light, dark, private) gets a coherent Firefox-style layering:
///
///   frame (tab strip)  <  toolbar  <  selected tab  /  address field
extension ChromeColors on BrowserPalette {
  /// Tab strip background (the darkest layer). Transparent on a gradient theme:
  /// the gradient is painted once behind the whole top of the window.
  Color get frame => hasGradient ? Colors.transparent : raised;

  /// Toolbar background (transparent on a gradient theme, like [frame]).
  Color get toolbar => hasGradient ? Colors.transparent : chrome;

  /// Selected-tab surface: lifted above the strip.
  Color get tabSelected => hasGradient
      ? gradientVeil(this)
      : (isDark
            ? Color.lerp(chrome, Colors.white, 0.04)!
            : Color.lerp(chrome, Colors.white, 0.75)!);

  /// Address-field resting colour.
  Color get field => hasGradient
      ? gradientVeil(this)
      : Color.alphaBlend(ink.withValues(alpha: isDark ? 0.10 : 0.06), chrome);

  /// Secondary text drawn straight on the strip/toolbar. On a gradient theme
  /// [muted] cannot hold 4.5:1 across every stop, so it is plain ink there.
  Color get onChromeMuted => hasGradient ? ink : muted;

  /// Address field while it has focus: always opaque, so what is typed never
  /// sits on a gradient.
  Color get fieldFocused => hasGradient ? (isDark ? chrome : Colors.white) : chrome;

  Color get hover => ink.withValues(alpha: isDark ? 0.12 : 0.08);
  Color get pressed => ink.withValues(alpha: isDark ? 0.20 : 0.14);
  Color get divider => soft;
  Color get shadow => Colors.black.withValues(alpha: isDark ? 0.45 : 0.14);
}

/// Deterministic colour for a site glyph (no network favicon needed).
Color glyphColorFor(String host) {
  var h = 0;
  for (final c in host.codeUnits) {
    h = (h * 31 + c) & 0x7FFFFFFF;
  }
  const hues = [
    210.0,
    262.0,
    330.0,
    8.0,
    28.0,
    150.0,
    180.0,
    48.0,
    290.0,
    120.0,
  ];
  return HSLColor.fromAHSL(1, hues[h % hues.length], 0.62, 0.46).toColor();
}

/// The site's real icon when Cinder has fetched it (from the site itself,
/// never a third-party icon service), otherwise a coloured letter tile.
class SiteGlyph extends StatelessWidget {
  const SiteGlyph({super.key, required this.host, this.size = 16, this.radius});

  final String host;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final clean = host.replaceFirst(RegExp(r'^www\.'), '');
    final r = BorderRadius.circular(radius ?? size * 0.28);
    return ListenableBuilder(
      listenable: FaviconService.instance,
      builder: (context, _) {
        final bytes = clean.isEmpty ? null : FaviconService.instance.iconFor(clean);
        if (bytes != null) {
          return SizedBox(
            width: size,
            height: size,
            child: ClipRRect(
              borderRadius: r,
              child: Image.memory(
                bytes,
                width: size,
                height: size,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => _letterTile(clean, r),
              ),
            ),
          );
        }
        return _letterTile(clean, r);
      },
    );
  }

  Widget _letterTile(String clean, BorderRadius r) {
    final letter = clean.isEmpty ? '•' : clean.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: clean.isEmpty ? Colors.grey : glyphColorFor(clean),
        borderRadius: r,
      ),
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.58,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// Square toolbar button with a Firefox-like hover/pressed background.
class ToolbarButton extends StatefulWidget {
  const ToolbarButton({
    super.key,
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 34,
    this.iconSize = 19,
    this.badge,
    this.active = false,
    this.iconWidget,
    this.semanticLabel,
  });

  final BrowserPalette palette;
  final IconData icon;

  /// Replaces [icon] (e.g. an extension's own image).
  final Widget? iconWidget;

  /// Spoken label; defaults to [tooltip].
  final String? semanticLabel;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  /// Small count/dot shown on the corner (e.g. active downloads).
  final String? badge;

  /// Draws the button as "on" (e.g. bookmarked star, open panel).
  final bool active;

  @override
  State<ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<ToolbarButton> {
  bool _hover = false;
  bool _down = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final enabled = widget.onPressed != null;
    final bg = !enabled
        ? Colors.transparent
        : _down
        ? p.pressed
        : (_hover || widget.active)
        ? p.hover
        : Colors.transparent;
    final fg = enabled ? p.ink : p.ink.withValues(alpha: 0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      value: widget.badge,
      toggled: widget.active ? true : null,
      excludeSemantics: true,
      onTap: widget.onPressed,
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: FocusableActionDetector(
          enabled: enabled,
          mouseCursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _down = true) : null,
            onTapUp: enabled ? (_) => setState(() => _down = false) : null,
            onTapCancel: () => setState(() => _down = false),
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(6),
                border: _focus ? Border.all(color: p.accent, width: 2) : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  widget.iconWidget ??
                      Icon(
                        widget.icon,
                        size: widget.iconSize,
                        color: widget.active ? p.accent : fg,
                      ),
                  if (widget.badge != null)
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.badge!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                      ),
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

/// Makes any custom-drawn control usable without a mouse and by Narrator:
/// it takes keyboard focus (Tab / arrows), activates on Enter or Space, shows
/// a clear focus ring, and exposes one spoken label with optional actions.
class A11yFocus extends StatefulWidget {
  const A11yFocus({
    super.key,
    required this.child,
    required this.label,
    required this.onActivate,
    required this.focusColor,
    this.hint,
    this.selected,
    this.radius = 8,
    this.onDelete,
    this.customActions = const {},
    this.focusNode,
  });

  final Widget child;
  final String label;
  final String? hint;
  final bool? selected;
  final VoidCallback onActivate;
  final Color focusColor;
  final double radius;

  /// Pressing Delete (e.g. close a tab).
  final VoidCallback? onDelete;

  /// Extra Narrator actions (shown in its actions menu).
  final Map<CustomSemanticsAction, VoidCallback> customActions;
  final FocusNode? focusNode;

  @override
  State<A11yFocus> createState() => _A11yFocusState();
}

class _A11yFocusState extends State<A11yFocus> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: widget.label,
      hint: widget.hint,
      onTap: widget.onActivate,
      customSemanticsActions: widget.customActions,
      excludeSemantics: true,
      child: FocusableActionDetector(
        focusNode: widget.focusNode,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.enter):
              const ActivateIntent(),
          const SingleActivator(LogicalKeyboardKey.space):
              const ActivateIntent(),
          if (widget.onDelete != null)
            const SingleActivator(LogicalKeyboardKey.delete):
                const _DeleteIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onActivate();
              return null;
            },
          ),
          _DeleteIntent: CallbackAction<_DeleteIntent>(
            onInvoke: (_) {
              widget.onDelete?.call();
              return null;
            },
          ),
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: _focused
                ? Border.all(color: widget.focusColor, width: 2)
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _DeleteIntent extends Intent {
  const _DeleteIntent();
}

/// The address-bar shell: a rounded field that gains an accent ring on focus.
class UrlBarFrame extends StatelessWidget {
  const UrlBarFrame({
    super.key,
    required this.palette,
    required this.focused,
    required this.child,
    this.height = 36,
  });

  final BrowserPalette palette;
  final bool focused;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      height: height,
      decoration: BoxDecoration(
        color: focused ? p.fieldFocused : p.field,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: focused ? p.accent : Colors.transparent,
          width: 2,
        ),
        boxShadow: focused
            ? [
                BoxShadow(
                  color: p.shadow,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// Slim bookmark chip used on the bookmarks toolbar.
class BookmarkChip extends StatefulWidget {
  const BookmarkChip({
    super.key,
    required this.palette,
    required this.title,
    required this.host,
    required this.onTap,
    this.onSecondaryTapDown,
  });

  final BrowserPalette palette;
  final String title;
  final String host;
  final VoidCallback onTap;
  final ValueChanged<TapDownDetails>? onSecondaryTapDown;

  @override
  State<BookmarkChip> createState() => _BookmarkChipState();
}

class _BookmarkChipState extends State<BookmarkChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return A11yFocus(
      label: '${widget.title}, bookmark',
      focusColor: p.accent,
      radius: 6,
      onActivate: widget.onTap,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapDown: widget.onSecondaryTapDown,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            constraints: const BoxConstraints(maxWidth: 170),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _hover ? p.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SiteGlyph(host: widget.host, size: 14),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink, fontSize: 12),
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
