import 'package:flutter/foundation.dart';

import 'package:saboor_browser/services/prefs_store.dart';

/// The blocks of the home page that can be turned on or off from Customize.
/// (Weather keeps its own `weather.enabled` switch in `WeatherService`.)
enum HomeCardId {
  topSites,
  privacy,
  downloads,
  bookmarks,
  recentlyClosed,
  recentPages,
}

/// Where the on/off choices live.
abstract class HomeCardStore {
  Future<bool?> getBool(String key);
  Future<void> setBool(String key, bool value);
}

/// The app's synced settings record ([PrefsStore]).
class PrefsHomeCardStore implements HomeCardStore {
  const PrefsHomeCardStore();

  @override
  Future<bool?> getBool(String key) => PrefsStore.instance.getBool(key);

  @override
  Future<void> setBool(String key, bool value) =>
      PrefsStore.instance.setBool(key, value);
}

/// Which home cards are shown. Every card defaults to on; a choice is saved as
/// `home.card.<id>`. For guests, settings reset each launch (see [PrefsStore]).
class HomeCardPrefs extends ChangeNotifier {
  HomeCardPrefs({HomeCardStore? store})
    : _store = store ?? const PrefsHomeCardStore();

  final HomeCardStore _store;
  final Map<HomeCardId, bool> _on = {};

  static String keyFor(HomeCardId id) => 'home.card.${id.name}';

  /// Reads the saved choices (call after the account's settings are loaded).
  Future<void> load() async {
    _on.clear();
    for (final id in HomeCardId.values) {
      final saved = await _store.getBool(keyFor(id));
      if (saved != null) _on[id] = saved;
    }
    notifyListeners();
  }

  bool isOn(HomeCardId id) => _on[id] ?? true;

  Future<void> setOn(HomeCardId id, bool on) async {
    _on[id] = on;
    notifyListeners();
    await _store.setBool(keyFor(id), on);
  }
}
