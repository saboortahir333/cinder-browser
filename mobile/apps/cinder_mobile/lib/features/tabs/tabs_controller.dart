import 'dart:async';

import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/foundation.dart';

import '../../engine/browser_tab.dart';

/// Owns the open tabs (in memory only: nothing is written to the device).
class TabsController extends ChangeNotifier {
  TabsController({SearchEngine? engine})
      : engine = engine ?? SearchEngines.defaultEngine {
    newTab();
  }

  final SearchEngine engine;
  final List<BrowserTab> _tabs = [];
  final StreamController<String> _notices = StreamController.broadcast();
  int _active = 0;
  int _nextId = 1;

  List<BrowserTab> get tabs => List.unmodifiable(_tabs);
  int get activeIndex => _active;
  BrowserTab get active => _tabs[_active];

  /// Short messages for the UI to show (blocked links and similar).
  Stream<String> get notices => _notices.stream;

  BrowserTab newTab({Uri? uri}) {
    final tab = BrowserTab(
      id: _nextId++,
      initialUri: uri,
      onNotice: _notices.add,
    );
    tab.addListener(notifyListeners);
    _tabs.add(tab);
    _active = _tabs.length - 1;
    notifyListeners();
    return tab;
  }

  void select(int index) {
    if (index < 0 || index >= _tabs.length || index == _active) return;
    _active = index;
    notifyListeners();
  }

  void close(int index) {
    if (index < 0 || index >= _tabs.length) return;
    final tab = _tabs.removeAt(index);
    tab.removeListener(notifyListeners);
    tab.dispose();
    if (_tabs.isEmpty) {
      newTab();
      return;
    }
    if (index < _active) {
      _active--;
    } else if (_active >= _tabs.length) {
      _active = _tabs.length - 1;
    }
    notifyListeners();
  }

  /// Handles text typed in the address bar. Returns an error message when the
  /// input was refused, or null when the active tab started loading.
  String? submit(String input) {
    final decision = UrlPolicy.resolveOmnibox(input, engine);
    final uri = decision.uri;
    if (decision.isBlocked || uri == null) {
      return decision.reason ?? 'That address cannot be opened.';
    }
    active.load(uri);
    return null;
  }

  @override
  void dispose() {
    for (final tab in _tabs) {
      tab.removeListener(notifyListeners);
      tab.dispose();
    }
    _notices.close();
    super.dispose();
  }
}
