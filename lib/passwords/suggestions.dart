import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';

/// One line of the drop-down shown under a login field.
sealed class SuggestionItem {
  const SuggestionItem();
}

/// Fill this saved login.
class LoginSuggestion extends SuggestionItem {
  const LoginSuggestion(this.entry);
  final VaultEntry entry;
}

/// Fill a freshly generated strong password.
class GeneratePasswordSuggestion extends SuggestionItem {
  const GeneratePasswordSuggestion();
}

/// What the drop-down offers, and which line is highlighted by the keyboard.
class SuggestionList {
  SuggestionList({required this.items, required this.origin, this.kind});

  static const int maxLogins = 5;

  final List<SuggestionItem> items;

  /// Origin of the page the list was built for.
  final String origin;
  final FieldKind? kind;

  /// How many saved logins there are beyond the ones shown.
  int hiddenLogins = 0;

  /// -1: nothing highlighted (typing and Enter work as usual).
  int highlight = -1;

  bool get isEmpty => items.isEmpty;
  bool get hasHighlight => highlight >= 0 && highlight < items.length;

  /// Builds the list for [kind] on a page, or `null` when there is nothing
  /// useful to offer (no saved logins, no new-password field).
  static SuggestionList? build({
    required PasswordVault vault,
    required String pageUrl,
    required String origin,
    required FieldKind kind,
  }) {
    if (kind == FieldKind.newPass) {
      return SuggestionList(
        items: const [GeneratePasswordSuggestion()],
        origin: origin,
        kind: kind,
      );
    }
    final logins = vault.loginsForPage(pageUrl);
    if (logins.isEmpty) return null;
    final shown = logins.take(maxLogins).toList();
    return SuggestionList(
      items: [for (final e in shown) LoginSuggestion(e)],
      origin: origin,
      kind: kind,
    )..hiddenLogins = logins.length - shown.length;
  }

  /// Arrow keys: the first press highlights the first (or last) line, then
  /// the highlight wraps.
  void move(SuggestionKey key) {
    if (items.isEmpty) return;
    if (key == SuggestionKey.down) {
      highlight = highlight < 0 ? 0 : (highlight + 1) % items.length;
    } else if (key == SuggestionKey.up) {
      highlight = highlight <= 0 ? items.length - 1 : highlight - 1;
    }
  }

  SuggestionItem? get highlighted => hasHighlight ? items[highlight] : null;
}
