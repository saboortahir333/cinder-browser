import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:saboor_browser/passwords/login_flow.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_generator.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_sync.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';
import 'package:saboor_browser/security/secret_clipboard.dart';
import 'package:saboor_browser/security/secure_storage.dart';
import 'package:saboor_browser/services/account_service.dart';
import 'package:saboor_browser/services/cloud_store.dart';

/// The password manager of one browser window: the vault, its sync with the
/// encrypted cloud, the clipboard, and the per-tab "did that login work?"
/// trackers.
///
/// It does not exist in private windows (nothing is saved or filled there).
class PasswordManager extends ChangeNotifier {
  PasswordManager({
    required this.vault,
    this.sync,
    SecretClipboard? clipboard,
    DateTime Function()? clock,
  }) : clipboard = clipboard ?? SecretClipboard(),
       _clock = clock ?? DateTime.now;

  final PasswordVault vault;
  final PasswordSync? sync;
  final SecretClipboard clipboard;
  final DateTime Function() _clock;

  final Map<String, LoginFlowTracker> _trackers = {};
  StreamSubscription<void>? _signedOutSub;
  AccountService? _account;
  Future<void> Function()? _beforeSignOut;
  AccountState? _lastState;
  bool _disposed = false;

  /// Opens the vault of [profileId] and, when [account] and [cloud] are given,
  /// starts syncing it end-to-end encrypted whenever the account is unlocked.
  static Future<PasswordManager> open({
    required String profileId,
    SecretStore? secrets,
    String? directory,
    AccountService? account,
    CloudStore? cloud,
  }) async {
    // Only a real OS secret store may hold the vault key; anywhere else the
    // vault stays in memory rather than writing a file nobody can reopen.
    final vault = Platform.isWindows || directory != null
        ? await PasswordVault.open(
            secrets: secrets ?? const OsSecretStore(),
            profileId: profileId,
            directory: directory,
          )
        : PasswordVault.memory(profileId: profileId);
    PasswordSync? sync;
    if (account != null && cloud != null) {
      sync = PasswordSync(vault: vault, cloud: cloud, keys: account)..attach();
    }
    final manager = PasswordManager(vault: vault, sync: sync);
    if (account != null && sync != null) manager._bindAccount(account);
    return manager;
  }

  void _bindAccount(AccountService account) {
    _account = account;
    _beforeSignOut = () => sync!.pushBeforeSignOut();
    account.beforeSignOut.add(_beforeSignOut!);
    _signedOutSub = account.onSignedOut.listen((_) {
      sync?.onSignedOut();
      notifyListeners();
    });
    account.addListener(_onAccountChanged);
    _onAccountChanged();
  }

  void _onAccountChanged() {
    final state = _account?.state;
    if (state == _lastState) return;
    _lastState = state;
    if (state == AccountState.unlocked) {
      // After the shell has reset its own caches for the new account.
      Timer(const Duration(milliseconds: 400), () {
        if (!_disposed) unawaited(sync?.syncNow());
      });
    }
  }

  // -- pages ----------------------------------------------------------------

  PasswordPageBridge newBridge() => PasswordPageBridge();

  LoginFlowTracker trackerFor(String tabId) =>
      _trackers.putIfAbsent(tabId, LoginFlowTracker.new);

  void forgetTab(String tabId) => _trackers.remove(tabId);

  DateTime get now => _clock();

  // -- actions --------------------------------------------------------------

  String generate(GeneratorOptions options) =>
      PasswordGenerator.generate(options);

  /// Stores what the user accepted in a save/update bubble. [username] and
  /// [password] are what the bubble shows (the user may have edited them).
  SaveOutcome acceptOffer(SaveOffer offer, {String? username, String? password}) {
    final user = username ?? offer.username;
    final pass = password ?? offer.password;
    if (offer.existingId != null) {
      final updated = vault.update(
        offer.existingId!,
        username: user,
        password: pass,
      );
      if (updated != null) return SaveOutcome.updated;
    }
    return vault.save(origin: offer.origin, username: user, password: pass).outcome;
  }

  /// Copies the password with the clipboard protections of [SecretClipboard]
  /// (kept out of Win+V history and the cloud clipboard, cleared after 30 s).
  Future<bool> copyPassword(VaultEntry e) => clipboard.copy(e.password);

  /// User names are not secrets: ordinary clipboard.
  Future<void> copyUsername(VaultEntry e) =>
      Clipboard.setData(ClipboardData(text: e.username));

  String siteLabel(VaultEntry e) => PasswordOrigin.label(e.origin);

  /// Pushes pending changes and removes a copied password (app exit).
  Future<void> shutdown() async {
    await clipboard.clearNow();
    await vault.flush();
  }

  @override
  void dispose() {
    _disposed = true;
    final account = _account;
    if (account != null) {
      account.removeListener(_onAccountChanged);
      final hook = _beforeSignOut;
      if (hook != null) account.beforeSignOut.remove(hook);
    }
    unawaited(_signedOutSub?.cancel());
    sync?.dispose();
    clipboard.dispose();
    vault.dispose();
    super.dispose();
  }
}
