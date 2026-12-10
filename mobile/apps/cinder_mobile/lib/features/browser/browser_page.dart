import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/appearance/appearance_controller.dart';
import '../../core/appearance/browser_palette.dart';
import '../appearance/appearance_page.dart';
import '../auth/account_page.dart';
import '../newtab/new_tab_view.dart';
import '../tabs/tab_switcher_page.dart';
import '../tabs/tabs_controller.dart';
import '../welcome/welcome_page.dart';
import 'browser_dock.dart';
import 'menu_sheet.dart';

/// Main screen: the page, with the address pill and navigation in a dock below.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late final TabsController _tabs = TabsController();
  final FocusNode _addressFocus = FocusNode();
  StreamSubscription<String>? _noticeSub;

  @override
  void initState() {
    super.initState();
    _noticeSub = _tabs.notices.listen(_showMessage);
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    _addressFocus.dispose();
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

  void _openMenu() {
    showCinderMenu(
      context,
      onNewTab: _tabs.newTab,
      onAccount: _openAccount,
      onAppearance: _openAppearance,
      onReplayWelcome: () => Navigator.of(context).push(WelcomePage.route()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppearanceScope.of(context)
        .paletteFor(MediaQuery.platformBrightnessOf(context));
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
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              statusBarIconBrightness:
                  palette.isDark ? Brightness.light : Brightness.dark,
              statusBarBrightness:
                  palette.isDark ? Brightness.dark : Brightness.light,
            ),
            child: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: IndexedStack(
                      index: _tabs.activeIndex,
                      children: [
                        for (final t in _tabs.tabs)
                          t.hasPage
                              ? SafeArea(
                                  bottom: false,
                                  child: WebViewWidget(
                                    key: ValueKey(t.id),
                                    controller: t.controller,
                                  ),
                                )
                              : NewTabView(
                                  onSearchTap: _addressFocus.requestFocus,
                                  onOpenLink: (uri) => _submit(uri.toString()),
                                ),
                      ],
                    ),
                  ),
                  BrowserDock(
                    url: tab.url,
                    progress: tab.isLoading ? tab.progress : null,
                    canGoBack: tab.canGoBack,
                    canGoForward: tab.canGoForward,
                    canReload: tab.hasPage,
                    tabCount: _tabs.tabs.length,
                    gradient: palette.chromeGradient,
                    pillFill: palette.hasGradient ? gradientVeil(palette) : null,
                    addressFocus: _addressFocus,
                    onSubmit: _submit,
                    onBack: tab.goBack,
                    onForward: tab.goForward,
                    onReload: tab.reload,
                    onTabs: _openTabs,
                    onMenu: _openMenu,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
