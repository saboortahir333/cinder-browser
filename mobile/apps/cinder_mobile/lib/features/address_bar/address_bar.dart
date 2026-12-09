import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/material.dart';

/// Address bar. Shows only the host while idle (so long or deceptive paths
/// cannot hide the real site) and the full address while being edited.
class AddressBar extends StatefulWidget {
  const AddressBar({
    super.key,
    required this.url,
    required this.onSubmit,
    this.fillColor,
  });

  final String? url;

  /// Background of the field; defaults to the theme's raised surface.
  final Color? fillColor;
  final void Function(String input) onSubmit;

  @override
  State<AddressBar> createState() => _AddressBarState();
}

class _AddressBarState extends State<AddressBar> {
  late final TextEditingController _text =
      TextEditingController(text: _display(widget.url));
  final FocusNode _focus = FocusNode();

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
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  IconData get _icon {
    final url = widget.url;
    if (url == null) return Icons.search;
    if (url.startsWith('https://')) return Icons.lock_outline;
    if (url.startsWith('http://')) return Icons.lock_open_outlined;
    return Icons.language;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final insecure = widget.url?.startsWith('http://') ?? false;
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.go,
      autocorrect: false,
      enableSuggestions: false,
      maxLines: 1,
      onSubmitted: (value) {
        _focus.unfocus();
        widget.onSubmit(value);
      },
      decoration: InputDecoration(
        hintText: 'Search or enter address',
        prefixIcon: Icon(_icon, size: 20, color: insecure ? scheme.error : null),
        filled: true,
        fillColor: widget.fillColor ?? scheme.surfaceContainerHighest,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
