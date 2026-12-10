import 'package:flutter/material.dart';

import 'core/appearance/appearance_controller.dart';
import 'core/appearance/browser_palette.dart';
import 'core/appearance/palette_theme.dart';
import 'features/auth/account_service.dart';
import 'features/browser/browser_page.dart';
import 'features/welcome/welcome_gate.dart';
import 'features/welcome/welcome_store.dart';

class CinderApp extends StatefulWidget {
  const CinderApp({super.key, required this.account, required this.welcome});

  final AccountService account;
  final WelcomeStore welcome;

  @override
  State<CinderApp> createState() => _CinderAppState();
}

class _CinderAppState extends State<CinderApp> with WidgetsBindingObserver {
  // Cinder's own Ember theme is the default; the phone's light/dark setting is
  // only followed if the user chooses "follow system".
  final AppearanceController _appearance = AppearanceController(
    palette: kPalettes.firstWhere((p) => p.id == 'ember'),
    followSystem: false,
  );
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
              home: WelcomeGate(
                store: widget.welcome,
                child: const BrowserPage(),
              ),
            );
          },
        ),
      ),
    );
  }
}
