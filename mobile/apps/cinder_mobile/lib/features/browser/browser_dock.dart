import 'package:flutter/material.dart';

import '../../core/theme/cinder_tokens.dart';
import '../address_bar/address_bar.dart';

/// The one rounded surface at the bottom of the browser: the address pill with
/// reload, and below it back, forward, tabs and the menu.
///
/// It takes plain values (never a tab object) so it can be built in tests
/// without a web view.
class BrowserDock extends StatelessWidget {
  const BrowserDock({
    super.key,
    required this.url,
    required this.progress,
    required this.canGoBack,
    required this.canGoForward,
    required this.canReload,
    required this.tabCount,
    required this.gradient,
    this.pillFill,
    this.addressFocus,
    required this.onSubmit,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onTabs,
    required this.onMenu,
  });

  final String? url;
  final double? progress;
  final bool canGoBack;
  final bool canGoForward;
  final bool canReload;
  final int tabCount;

  /// Painted behind the dock on gradient themes; solid themes use the chrome
  /// colour with a hairline on top.
  final Gradient? gradient;
  final Color? pillFill;
  final FocusNode? addressFocus;
  final ValueChanged<String> onSubmit;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onReload;
  final VoidCallback onTabs;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius:
          const BorderRadius.vertical(top: Radius.circular(CinderRadii.sheet)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: gradient == null ? scheme.surface : null,
          gradient: gradient,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (gradient == null)
              SizedBox(height: 1, child: ColoredBox(color: scheme.outlineVariant)),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AddressBar(
                      url: url,
                      progress: progress,
                      focusNode: addressFocus,
                      fillColor: pillFill,
                      onSubmit: onSubmit,
                      trailing: IconButton(
                        tooltip: 'Reload',
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: canReload ? onReload : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: canGoBack ? onBack : null,
                        ),
                        IconButton(
                          tooltip: 'Forward',
                          icon: const Icon(Icons.arrow_forward_rounded),
                          onPressed: canGoForward ? onForward : null,
                        ),
                        _TabCountButton(count: tabCount, onTap: onTabs),
                        IconButton(
                          tooltip: 'Menu',
                          icon: const Icon(Icons.more_horiz_rounded),
                          onPressed: onMenu,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabCountButton extends StatelessWidget {
  const _TabCountButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    final label = count > 99 ? '99+' : '$count';
    return Semantics(
      button: true,
      label: 'Open tabs, $count open',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              padding: const EdgeInsets.all(2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: color, width: 2),
                borderRadius: BorderRadius.circular(9),
              ),
              child: FittedBox(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
