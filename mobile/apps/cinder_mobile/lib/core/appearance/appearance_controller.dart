import 'package:flutter/material.dart';

import 'browser_palette.dart';
import 'wallpaper_catalog.dart';

/// The user's theme and wallpaper choices.
///
/// Held in memory only for now. When the sync milestone lands these values will
/// be saved as one encrypted record (the ids match desktop), so nothing is
/// written to the phone.
class AppearanceController extends ChangeNotifier {
  AppearanceController({
    BrowserPalette? palette,
    Wallpaper? wallpaper,
    bool followSystem = true,
  })  : _chosen = palette ?? kPalettes.first,
        _wallpaper = wallpaper ?? WallpaperCatalog.defaultWallpaper,
        // A named parameter cannot be private, so it cannot be a formal.
        // ignore: prefer_initializing_formals
        _followSystem = followSystem;

  BrowserPalette _chosen;
  Wallpaper _wallpaper;
  bool _followSystem;
  double _soften = 0.25;

  static const double maxSoften = 0.6;

  /// When true the theme switches between Cinder Light and Cinder Dark with the
  /// phone's own light/dark setting.
  bool get followSystem => _followSystem;
  BrowserPalette get chosenPalette => _chosen;
  Wallpaper get wallpaper => _wallpaper;

  /// 0..[maxSoften]: how strongly the wallpaper is faded behind the text.
  double get soften => _soften;

  BrowserPalette _byId(String id) => kPalettes.firstWhere((p) => p.id == id);

  BrowserPalette paletteFor(Brightness platformBrightness) {
    if (!_followSystem) return _chosen;
    return _byId(platformBrightness == Brightness.dark ? 'cinder-dark' : 'cinder');
  }

  void setPalette(BrowserPalette palette) {
    _chosen = palette;
    _followSystem = false;
    notifyListeners();
  }

  void useSystemTheme() {
    if (_followSystem) return;
    _followSystem = true;
    notifyListeners();
  }

  void setWallpaper(Wallpaper wallpaper) {
    if (_wallpaper.id == wallpaper.id) return;
    _wallpaper = wallpaper;
    notifyListeners();
  }

  void setSoften(double value) {
    _soften = value.clamp(0, maxSoften).toDouble();
    notifyListeners();
  }
}

/// Makes the [AppearanceController] available to the whole widget tree.
class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppearanceScope>();
    assert(scope != null, 'No AppearanceScope above this widget.');
    return scope!.notifier!;
  }
}
