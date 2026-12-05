import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/services/profile_registry.dart';

/// Opens the profile switcher (Ctrl+Shift+M): the profiles on this PC, a way to
/// open one in a new window, and a field to make a new one.
///
/// [onOpen] and [onCreate] return a short problem to show ("Could not open a
/// new window."), or null on success, after which the switcher closes. Each
/// profile is its own window with its own logins and cookies, so "switching"
/// opens that profile's window and leaves this one as it is.
Future<void> showProfileSwitcher(
  BuildContext context, {
  required BrowserPalette palette,
  required List<ProfileEntry> Function() profiles,
  required Future<String?> Function(String id) onOpen,
  required Future<String?> Function(String name) onCreate,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close profiles',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (context, animation, _, child) {
      if (MediaQuery.of(context).disableAnimations) return child;
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: child,
      );
    },
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
            child: ProfileSwitcherPanel(
              palette: palette,
              profiles: profiles,
              onOpen: onOpen,
              onCreate: onCreate,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Colours for the round initials, dark enough for white text (4.5:1 or more).
const List<Color> kProfileColors = [
  Color(0xFF2563EB),
  Color(0xFFB91C1C),
  Color(0xFFB45309),
  Color(0xFF047857),
  Color(0xFF6D28D9),
  Color(0xFFBE185D),
  Color(0xFF0F766E),
  Color(0xFF475569),
];

/// The same profile always gets the same colour.
Color profileColor(String id) {
  var h = 0;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return kProfileColors[h % kProfileColors.length];
}

class ProfileSwitcherPanel extends StatefulWidget {
  const ProfileSwitcherPanel({
    super.key,
    required this.palette,
    required this.profiles,
    required this.onOpen,
    required this.onCreate,
    required this.onClose,
  });

  final BrowserPalette palette;
  final List<ProfileEntry> Function() profiles;
  final Future<String?> Function(String id) onOpen;
  final Future<String?> Function(String name) onCreate;
  final VoidCallback onClose;

  @override
  State<ProfileSwitcherPanel> createState() => _ProfileSwitcherPanelState();
}

class _ProfileSwitcherPanelState extends State<ProfileSwitcherPanel> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  late List<ProfileEntry> _profiles;
  bool _busy = false;
  bool _done = false;
  String? _problem; // from opening or creating
  String? _nameProblem; // from checking the typed name

  @override
  void initState() {
    super.initState();
    _profiles = widget.profiles();
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_done) return;
    _done = true;
    widget.onClose();
  }

  /// Runs [action]; closes on success, shows the problem otherwise. Only one
  /// action runs at a time, so a double click cannot open two windows.
  Future<void> _run(Future<String?> Function() action) async {
    if (_busy || _done) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      problem = await action();
    } catch (_) {
      problem = 'Something went wrong. Please try again.';
    }
    if (!mounted) return;
    if (problem == null) {
      _dismiss();
      return;
    }
    setState(() {
      _busy = false;
      _problem = problem;
      _profiles = widget.profiles();
    });
  }

  void _open(ProfileEntry p) {
    if (p.isCurrent) return;
    _run(() => widget.onOpen(p.id));
  }

  void _create() {
    if (_busy || _done) return;
    final problem = ProfileRegistry.validateName(
      _field.text,
      existingNames: [for (final p in _profiles) p.name],
    );
    if (problem != null) {
      setState(() => _nameProblem = problem);
      _focus.requestFocus();
      return;
    }
    setState(() => _nameProblem = null);
    final name = ProfileRegistry.cleanName(_field.text);
    _run(() => widget.onCreate(name));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
      _dismiss();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final dark = p.isDark;
    return Focus(
      // Holds the keyboard focus on opening, so Esc works straight away and
      // Tab starts at the first button.
      autofocus: true,
      onKeyEvent: _onKey,
      child: Material(
        color: p.chrome,
        elevation: 14,
        shadowColor: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: (dark ? Colors.white : Colors.black).withValues(alpha: dark ? 0.16 : 0.10),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Profiles',
                          style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close (Esc)',
                      onPressed: _dismiss,
                      icon: Icon(Icons.close_rounded, color: p.muted, size: 20),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                child: Text(
                  'Each profile keeps its own logins, cookies and settings. '
                  'Opening one starts a new window.',
                  style: TextStyle(color: p.muted, fontSize: 13, height: 1.35),
                ),
              ),
              Divider(height: 1, color: p.muted.withValues(alpha: 0.25)),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  itemCount: _profiles.length,
                  itemBuilder: (context, i) => _ProfileRow(
                    key: ValueKey(_profiles[i].id),
                    profile: _profiles[i],
                    palette: p,
                    enabled: !_busy,
                    onOpen: () => _open(_profiles[i]),
                  ),
                ),
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      style: TextStyle(color: Colors.red.shade400, fontSize: 13),
                    ),
                  ),
                ),
              Divider(height: 1, color: p.muted.withValues(alpha: 0.25)),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _field,
                        focusNode: _focus,
                        enabled: !_busy,
                        maxLength: ProfileRegistry.maxNameLength,
                        maxLengthEnforcement: MaxLengthEnforcement.enforced,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) {
                          if (_nameProblem != null) setState(() => _nameProblem = null);
                        },
                        onSubmitted: (_) => _create(),
                        style: TextStyle(color: p.ink, fontSize: 14),
                        cursorColor: p.accent,
                        decoration: InputDecoration(
                          isDense: true,
                          counterText: '',
                          labelText: 'New profile',
                          hintText: 'e.g. Work',
                          errorText: _nameProblem,
                          labelStyle: TextStyle(color: p.muted),
                          hintStyle: TextStyle(color: p.muted),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: p.muted.withValues(alpha: 0.4)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: p.accent, width: 2),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: FilledButton(
                        onPressed: _busy ? null : _create,
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.accent.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        ),
                        child: const Text('Create'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    super.key,
    required this.profile,
    required this.palette,
    required this.enabled,
    required this.onOpen,
  });

  final ProfileEntry profile;
  final BrowserPalette palette;
  final bool enabled;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final e = profile;
    final initial = e.name.isEmpty ? '?' : String.fromCharCode(e.name.runes.first).toUpperCase();
    final canOpen = enabled && !e.isCurrent;

    return Semantics(
      button: !e.isCurrent,
      selected: e.isCurrent,
      label: e.isCurrent ? '${e.name}, this window' : 'Open ${e.name} in a new window',
      onTap: canOpen ? onOpen : null,
      excludeSemantics: true,
      child: Material(
        color: e.isCurrent ? p.accent.withValues(alpha: p.isDark ? 0.22 : 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: canOpen ? onOpen : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: profileColor(e.id), shape: BoxShape.circle),
                  child: Text(
                    initial,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 10),
                if (e.isCurrent)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'This window',
                      maxLines: 1,
                      style: TextStyle(color: p.accent, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  )
                else
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: enabled ? p.muted : p.muted.withValues(alpha: 0.4),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
