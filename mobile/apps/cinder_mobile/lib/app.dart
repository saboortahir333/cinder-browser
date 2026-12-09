import 'package:flutter/material.dart';

import 'core/appearance/appearance_controller.dart';
import 'core/appearance/palette_theme.dart';
import 'features/auth/account_service.dart';
import 'features/browser/browser_page.dart';

class CinderApp extends StatefulWidget {
  const CinderApp({super.key, required this.account});

  final AccountService account;

  @override
  State<CinderApp> createState() => _CinderAppState();
}

class _CinderAppState extends State<CinderApp> with WidgetsBindingObserver {
  final AppearanceController _appearance = AppearanceController();
  Brightness _platform =
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.account.onLifecycle(state);
  }

  @override
  void didChangePlatformBrightness() {
    setState(() {
      _platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appearance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AccountScope(
      service: widget.account,
      child: AppearanceScope(
        controller: _appearance,
        child: ListenableBuilder(
          listenable: _appearance,
          builder: (context, _) {
            return MaterialApp(
              title: 'Cinder',
              debugShowCheckedModeBanner: false,
              theme: themeFromPalette(_appearance.paletteFor(_platform)),
              home: const BrowserPage(),
            );
          },
        ),
      ),
    );
  }
}
