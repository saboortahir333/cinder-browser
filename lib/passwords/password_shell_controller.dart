import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:saboor_browser/passwords/login_flow.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_generator.dart';
import 'package:saboor_browser/passwords/password_manager.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/suggestions.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';

/// What the controller needs to know about, and do in, one browser tab.
/// Closures, so it always sees the tab's *current* address and web view.
class TabPasswordContext {
  const TabPasswordContext({
    required this.tabId,
    required this.bridge,
    required this.url,
    required this.zoom,
    required this.runScript,
    required this.isActive,
  });

  final String tabId;
  final PasswordPageBridge bridge;
  final String Function() url;
  final double Function() zoom;
  final Future<dynamic> Function(String script) runScript;
  final bool Function() isActive;
}

enum FillOutcome { filled, noForm, blocked }

/// Connects the login script in the pages to the browser's own UI: it
/// receives the (validated) page messages, decides which drop-down or
/// "save password?" bubble to show, and performs fills. The widgets only
/// draw what it says.
class PasswordShellController extends ChangeNotifier {
  PasswordShellController(
    this.manager, {
    this.offerTtl = const Duration(minutes: 5),
    this.generatorOptions = const GeneratorOptions(),
  });

  final PasswordManager manager;
  final Duration offerTtl;

  /// What "Suggest strong password" produces.
  final GeneratorOptions generatorOptions;

  // -- what the UI shows ----------------------------------------------------

  /// The drop-down under a login field (active tab only).
  SuggestionList? suggestions;

  /// The field's rectangle in page (CSS) pixels, and the tab's zoom.
  FieldRect? fieldRect;
  double fieldZoom = 1.0;
  String? suggestionsTabId;

  /// "Save password?" waiting for the user.
  SaveOffer? offer;
  String? offerTabId;

  final StreamController<String> _notices = StreamController<String>.broadcast();

  /// Short messages for a snack bar ("Password saved").
  Stream<String> get notices => _notices.stream;

  final Map<String, bool> _pageHasLoginForm = {};
  TabPasswordContext? _suggestionContext;
  Timer? _offerTimer;
  String? _activeTabId;

  /// Whether the page in [tabId] showed a password field the last time it
  /// reported.
  bool pageHasLoginForm(String tabId) => _pageHasLoginForm[tabId] ?? false;

  // -- messages from pages --------------------------------------------------

  /// Handles a raw message from a page. Returns false when it is not one of
  /// ours (the caller may try other message types); true when it was ours,
  /// whether or not anything came of it.
  bool handleMessage(TabPasswordContext ctx, dynamic raw) {
    final msg = ctx.bridge.parse(raw, senderUrl: ctx.url());
    if (msg == null) return false;
    switch (msg) {
      case FieldFocusMessage():
        _onFocus(ctx, msg);
      case DismissMessage():
        if (suggestionsTabId == ctx.tabId) _clearSuggestions();
      case KeyMessage():
        _onKey(ctx, msg);
      case SubmitMessage():
        if (suggestionsTabId == ctx.tabId) _clearSuggestions();
        manager.trackerFor(ctx.tabId).onSubmit(msg, manager.now);
      case FormsMessage():
        _pageHasLoginForm[ctx.tabId] = msg.passwordFields > 0;
        final found = manager
            .trackerFor(ctx.tabId)
            .onForms(msg, manager.now, manager.vault);
        if (found != null) _showOffer(found, ctx.tabId);
        notifyListeners();
    }
    return true;
  }

  void _onFocus(TabPasswordContext ctx, FieldFocusMessage m) {
    if (!ctx.isActive()) return;
    final list = SuggestionList.build(
      vault: manager.vault,
      pageUrl: ctx.url(),
      origin: m.origin,
      kind: m.kind,
    );
    if (list == null) {
      if (suggestionsTabId == ctx.tabId) _clearSuggestions();
      return;
    }
    suggestions = list;
    fieldRect = m.rect;
    fieldZoom = ctx.zoom();
    suggestionsTabId = ctx.tabId;
    _suggestionContext = ctx;
    notifyListeners();
    unawaited(_tell(ctx, armed: true, navigating: false));
  }

  void _onKey(TabPasswordContext ctx, KeyMessage m) {
    final list = suggestions;
    if (list == null || suggestionsTabId != ctx.tabId) return;
    if (m.key == SuggestionKey.enter) {
      final item = list.highlighted;
      if (item != null) unawaited(pick(item));
      return;
    }
    list.move(m.key);
    notifyListeners();
    unawaited(_tell(ctx, armed: true, navigating: list.hasHighlight));
  }

  Future<void> _tell(
    TabPasswordContext ctx, {
    required bool armed,
    required bool navigating,
  }) async {
    try {
      await ctx.runScript(
        ctx.bridge.stateScript(armed: armed, navigating: navigating),
      );
    } catch (_) {}
  }

  // -- suggestions ----------------------------------------------------------

  void _clearSuggestions() {
    final ctx = _suggestionContext;
    suggestions = null;
    fieldRect = null;
    suggestionsTabId = null;
    _suggestionContext = null;
    notifyListeners();
    if (ctx != null) unawaited(_tell(ctx, armed: false, navigating: false));
  }

  void dismissSuggestions() {
    if (suggestions != null) _clearSuggestions();
  }

  /// The user chose a line of the drop-down.
  Future<FillOutcome> pick(SuggestionItem item) async {
    final ctx = _suggestionContext;
    if (ctx == null) return FillOutcome.noForm;
    _clearSuggestions();
    switch (item) {
      case LoginSuggestion(:final entry):
        return fillLogin(ctx, entry);
      case GeneratePasswordSuggestion():
        return fillGenerated(ctx);
    }
  }

  /// Fills a saved login into the page's form (the one the cursor is in, else
  /// the first visible login form).
  Future<FillOutcome> fillLogin(TabPasswordContext ctx, VaultEntry entry) async {
    final url = ctx.url();
    final pageOrigin = PasswordOrigin.of(url);
    // The last line of defence: never fill a login into a page it does not
    // belong to, whatever called us.
    if (pageOrigin == null ||
        !PasswordOrigin.matches(entry.origin, pageOrigin)) {
      return FillOutcome.blocked;
    }
    final script = ctx.bridge.fillScript(
      pageUrl: url,
      username: entry.username,
      password: entry.password,
    );
    final ok = await _run(ctx, script);
    if (!ok) {
      _notices.add("Cinder couldn't find a sign-in form on this page.");
      return FillOutcome.noForm;
    }
    manager.vault.markUsed(entry.id);
    return FillOutcome.filled;
  }

  Future<FillOutcome> fillGenerated(TabPasswordContext ctx) async {
    final url = ctx.url();
    final origin = PasswordOrigin.of(url);
    if (origin == null) return FillOutcome.blocked;
    final password = manager.generate(generatorOptions);
    final script = ctx.bridge.fillScript(
      pageUrl: url,
      username: '',
      password: password,
      newPassword: true,
    );
    final ok = await _run(ctx, script);
    if (!ok) {
      _notices.add("Cinder couldn't find a new-password field on this page.");
      return FillOutcome.noForm;
    }
    manager.trackerFor(ctx.tabId).noteGenerated(origin, password, manager.now);
    _notices.add('Strong password filled. Cinder will offer to save it when you submit.');
    return FillOutcome.filled;
  }

  Future<bool> _run(TabPasswordContext ctx, String script) async {
    try {
      final result = await ctx.runScript(script);
      return result is Map && result['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  // -- tabs and navigation --------------------------------------------------

  /// The active tab changed (or the first one was shown).
  void activeTabChanged(String? tabId) {
    _activeTabId = tabId;
    if (suggestionsTabId != null && suggestionsTabId != tabId) {
      _clearSuggestions();
    }
    notifyListeners();
  }

  /// A tab started showing another document.
  void pageNavigated(String tabId) {
    if (suggestionsTabId == tabId) _clearSuggestions();
    _pageHasLoginForm.remove(tabId);
  }

  void tabClosed(String tabId) {
    manager.forgetTab(tabId);
    _pageHasLoginForm.remove(tabId);
    if (suggestionsTabId == tabId) _clearSuggestions();
    if (offerTabId == tabId) _dropOffer();
  }

  // -- save offers ----------------------------------------------------------

  /// The offer to show now, if it belongs to the active tab.
  SaveOffer? get visibleOffer =>
      offer != null && offerTabId == _activeTabId ? offer : null;

  void _showOffer(SaveOffer next, String tabId) {
    offer = next;
    offerTabId = tabId;
    _offerTimer?.cancel();
    _offerTimer = Timer(offerTtl, _dropOffer);
    notifyListeners();
  }

  void _dropOffer() {
    _offerTimer?.cancel();
    _offerTimer = null;
    final had = offer != null;
    offer = null;
    offerTabId = null;
    if (had) notifyListeners();
  }

  /// "Save" / "Update" in the bubble.
  void acceptOffer(String username, String password) {
    final current = offer;
    if (current == null) return;
    final outcome = manager.acceptOffer(
      current,
      username: username,
      password: password,
    );
    _dropOffer();
    _notices.add(switch (outcome) {
      SaveOutcome.created => 'Password saved.',
      SaveOutcome.updated => 'Password updated.',
      SaveOutcome.unchanged => 'That password was already saved.',
      SaveOutcome.full => 'Your password vault is full.',
      SaveOutcome.rejected => 'The password could not be saved.',
    });
  }

  /// "Never for this site".
  void neverForSite() {
    final current = offer;
    if (current == null) return;
    manager.vault.setNeverSave(current.origin, true);
    _dropOffer();
    _notices.add('Cinder will not offer to save passwords for ${PasswordOrigin.label(current.origin)}.');
  }

  /// "Not now" / the bubble's close button.
  void dismissOffer() => _dropOffer();

  @override
  void dispose() {
    _offerTimer?.cancel();
    unawaited(_notices.close());
    super.dispose();
  }
}
