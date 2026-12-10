import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/material.dart';

import '../../shared/widgets/ember_progress.dart';

/// The address pill. Shows only the host while idle (so long or deceptive
/// paths cannot hide the real site) and the full address while being edited.
/// While a page loads, an ember line burns along its lower edge.
class AddressBar extends StatefulWidget {
  const AddressBar({
    super.key,
    required this.url,
    required this.onSubmit,
    this.fillColor,
    this.progress,
    this.focusNode,
    this.trailing,
  });

  final String? url;

  /// Background of the pill; defaults to the theme's raised surface.
  final Color? fillColor;
  final void Function(String input) onSubmit;

  /// 0..1 while loading, null when idle.
  final double? progress;

  /// Lets the start page focus the pill from outside.
  final FocusNode? focusNode;

  /// Shown at the right end of the pill (the reload button).
  final Widget? trailing;

  @override
  State<AddressBar> createState() => _AddressBarState();
}

class _AddressBarState extends State<AddressBar> {
  late final TextEditingController _text =
      TextEditingController(text: _display(widget.url));
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  late final bool _ownsFocus = widget.focusNode == null;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  static String _display(String? url) {
    if (url == null || url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    return UrlPolicy.displayHost(uri.host);
  }

  void _onFocusChange() {
    if (_focus.hasFocus) {
      _text.text = widget.url ?? '';
      _text.selection =
          TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    } else {
      _text.text = _display(widget.url);
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(AddressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.url != widget.url) {
      _text.text = _display(widget.url);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    if (_ownsFocus) _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  IconData get _icon {
    final url = widget.url;
    if (url == null) return Icons.search_rounded;
    if (url.startsWith('https://')) return Icons.lock_outline_rounded;
    if (url.startsWith('http://')) return Icons.lock_open_outlined;
    return Icons.language_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final insecure = widget.url?.startsWith('http://') ?? false;
    final fill = widget.fillColor ?? scheme.surfaceContainerHighest;
    const shape = StadiumBorder();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: fill,
          shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
        ),
        child: ClipPath(
          clipper: const ShapeBorderClipper(shape: shape),
          child: Stack(
            alignment: Alignment.bottomLeft,
            children: [
              Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 8),
                    child: Icon(
                      _icon,
                      size: 20,
                      color: insecure ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      autocorrect: false,
                      enableSuggestions: false,
                      maxLines: 1,
                      style: const TextStyle(fontSize: 16),
                      onSubmitted: (value) {
                        _focus.unfocus();
                        widget.onSubmit(value);
                      },
                      decoration: const InputDecoration(
                        hintText: 'Search or enter address',
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  widget.trailing ?? const SizedBox(width: 12),
                ],
              ),
              if (widget.progress != null)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 0,
                  child: EmberProgressLine(value: widget.progress),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
