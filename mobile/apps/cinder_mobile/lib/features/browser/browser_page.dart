import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/browser_palette.dart';
import '../address_bar/address_bar.dart';
import '../appearance/appearance_page.dart';
import '../auth/account_page.dart';
import '../newtab/new_tab_view.dart';
import '../tabs/tab_switcher_page.dart';
import '../tabs/tabs_controller.dart';

/// Main screen: address bar on top, page in the middle, navigation bar below.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late final TabsController _tabs = TabsController();
  StreamSubscription<String>? _noticeSub;

  @override
  void initState() {
    super.initState();
    _noticeSub = _tabs.notices.listen(_showMessage);
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _submit(String input) {
    final error = _tabs.submit(input);
    if (error != null) _showMessage(error);
  }

  void _openTabs() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TabSwitcherPage(controller: _tabs),
      ),
    );
  }

  void _openAccount() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AccountPage()),
    );
  }

  void _openAppearance() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AppearancePage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppearanceScope.of(context)
        .paletteFor(MediaQuery.platformBrightnessOf(context));
    final barGradient = palette.chromeGradient;
    return ListenableBuilder(
      listenable: _tabs,
      builder: (context, _) {
        final tab = _tabs.active;
        return PopScope(
          // Back goes back in the page first; only at the start of history
          // does it leave the app.
          canPop: !tab.canGoBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) tab.goBack();
          },
          child: Scaffold(
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  // Gradient themes paint the toolbar (status bar area
                  // included), exactly as on desktop.
                  DecoratedBox(
                    decoration: BoxDecoration(gradient: barGradient),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: AddressBar(
                          url: tab.url,
                          onSubmit: _submit,
                          fillColor:
                              palette.hasGradient ? gradientVeil(palette) : null,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 2,
                    child: tab.isLoading
                        ? LinearProgressIndicator(value: tab.progress)
                        : null,
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: _tabs.activeIndex,
                      children: [
                        for (final t in _tabs.tabs)
                          t.hasPage
                              ? WebViewWidget(
                                  key: ValueKey(t.id),
                                  controller: t.controller,
                                )
                              : const NewTabView(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: DecoratedBox(
              decoration: BoxDecoration(gradient: barGradient),
              child: BottomAppBar(
              height: 56,
              padding: EdgeInsets.zero,
              color: palette.hasGradient ? Colors.transparent : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: tab.canGoBack ? tab.goBack : null,
                  ),
                  IconButton(
                    tooltip: 'Forward',
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: tab.canGoForward ? tab.goForward : null,
                  ),
                  IconButton(
                    tooltip: 'Reload',
                    icon: const Icon(Icons.refresh),
                    onPressed: tab.hasPage ? tab.reload : null,
                  ),
                  _TabCountButton(count: _tabs.tabs.length, onTap: _openTabs),
                  PopupMenuButton<String>(
                    tooltip: 'Menu',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (value) {
                      if (value == 'new') _tabs.newTab();
                      if (value == 'appearance') _openAppearance();
                      if (value == 'account') _openAccount();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'new', child: Text('New tab')),
                      PopupMenuItem(value: 'account', child: Text('Account & sync')),
                      PopupMenuItem(
                        value: 'appearance',
                        child: Text('Themes & wallpapers'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ),
          ),
        );
      },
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
    return Semantics(
      button: true,
      label: 'Open tabs, $count open',
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
