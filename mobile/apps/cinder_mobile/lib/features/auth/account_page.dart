import 'dart:async';

import 'package:cinder_core/cinder_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/widgets/cinder_page.dart';
import 'account_service.dart';
import 'device_security.dart';
import 'passphrase_meter.dart';

/// One screen for the whole account journey. What it shows follows the account
/// state: sign in, create the sync passphrase, unlock, or the signed-in summary.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  /// Set right after the vault is created and kept until the user confirms they
  /// saved it. It is never stored anywhere.
  String? _recoveryKey;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final Widget body;
    if (!account.isAvailable) {
      body = const _Notice(
        icon: Icons.cloud_off_outlined,
        title: 'Sync is not set up in this build',
        text: 'The browser works as normal. Signing in needs this app to be '
            'built with a server address.',
      );
    } else if (_recoveryKey != null) {
      body = _RecoveryKeyView(
        recoveryKey: _recoveryKey!,
        onDone: () => setState(() => _recoveryKey = null),
      );
    } else {
      body = switch (account.state) {
        AccountState.guest => const _SignInForm(),
        AccountState.needsVaultSetup => _VaultSetupForm(
            onCreated: (key) => setState(() => _recoveryKey = key),
          ),
        AccountState.locked => const _UnlockForm(),
        AccountState.unlocked => const _AccountSummary(),
      };
    }
    return CinderPage(
      title: 'Account',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [body],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _SignInForm extends StatefulWidget {
  const _SignInForm();

  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  String? _message;
  bool _isError = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final account = AccountScope.of(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = _creating
        ? await account.signUp(_email.text, _password.text)
        : await account.signIn(_email.text, _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = result.message;
      _isError = !result.ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _creating ? 'Create your account' : 'Sign in',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Sync your bookmarks, history and passwords between devices. '
            'Everything is encrypted on your phone before it is uploaded.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'E-mail',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: [
              _creating ? AutofillHints.newPassword : AutofillHints.password,
            ],
            enabled: !_busy,
            onSubmitted: (_) => _busy ? null : _submit(),
            decoration: InputDecoration(
              labelText: 'Account password',
              helperText: _creating ? 'At least 12 characters' : null,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(
              _message!,
              style: TextStyle(color: _isError ? scheme.error : scheme.primary),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_creating ? 'Create account' : 'Sign in'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _creating = !_creating;
                      _message = null;
                    }),
            child: Text(
              _creating ? 'I already have an account' : 'Create a new account',
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _VaultSetupForm extends StatefulWidget {
  const _VaultSetupForm({required this.onCreated});

  final void Function(String recoveryKey) onCreated;

  @override
  State<_VaultSetupForm> createState() => _VaultSetupFormState();
}

class _VaultSetupFormState extends State<_VaultSetupForm> {
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_pass.text != _confirm.text) {
      setState(() => _error = 'The two passphrases do not match.');
      return;
    }
    final account = AccountScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await account.createVault(_pass.text);
    if (!mounted) return;
    if (result.ok && result.recoveryKey != null) {
      widget.onCreated(result.recoveryKey!);
    } else {
      setState(() {
        _busy = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Create your sync passphrase',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'This passphrase locks your data on your devices. Cinder never sees '
          'it and cannot reset it. If you lose it, your recovery key (shown '
          'next) is the only way back in.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _pass,
          obscureText: true,
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: 'Sync passphrase',
            border: OutlineInputBorder(),
          ),
        ),
        PassphraseMeter(controller: _pass),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          obscureText: true,
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: 'Repeat passphrase',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: scheme.error)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _create,
          child: _busy
              ? const Text('Creating... this takes a few seconds')
              : const Text('Create vault'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _RecoveryKeyView extends StatefulWidget {
  const _RecoveryKeyView({required this.recoveryKey, required this.onDone});

  final String recoveryKey;
  final VoidCallback onDone;

  @override
  State<_RecoveryKeyView> createState() => _RecoveryKeyViewState();
}

class _RecoveryKeyViewState extends State<_RecoveryKeyView> {
  bool _saved = false;
  Timer? _clearTimer;

  @override
  void dispose() {
    _clearTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.recoveryKey));
    // Do not leave the key on the clipboard: clear it after 30 seconds, but
    // only if it is still ours.
    _clearTimer?.cancel();
    final key = widget.recoveryKey;
    _clearTimer = Timer(const Duration(seconds: 30), () async {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == key) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied. It will be cleared in 30 seconds.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = VaultCrypto.recoveryKeyLines(widget.recoveryKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Save your recovery key', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'This is shown only once. If you forget your passphrase, this key is '
          'the only way to open your data. Write it down and keep it somewhere safe.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            lines.join('\n'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 18,
              height: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _copy,
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy'),
        ),
        CheckboxListTile(
          value: _saved,
          onChanged: (v) => setState(() => _saved = v ?? false),
          title: const Text('I have saved my recovery key'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saved ? widget.onDone : null,
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _UnlockForm extends StatefulWidget {
  const _UnlockForm();

  @override
  State<_UnlockForm> createState() => _UnlockFormState();
}

class _UnlockFormState extends State<_UnlockForm> {
  final _secret = TextEditingController();
  bool _useRecovery = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final account = AccountScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = _useRecovery
        ? await account.unlockWithRecoveryKey(_secret.text)
        : await account.unlock(_secret.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = result.ok ? null : result.message;
    });
  }

  Future<void> _unlockWithDevice() async {
    final account = AccountScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await account.unlockWithDevice();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = result.ok ? null : result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = AccountScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Unlock your data', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Signed in as ${account.email ?? 'your account'}. Enter your '
          '${_useRecovery ? 'recovery key' : 'sync passphrase'} to open your '
          'synced data on this phone.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _secret,
          obscureText: !_useRecovery,
          autocorrect: false,
          enabled: !_busy,
          textCapitalization:
              _useRecovery ? TextCapitalization.characters : TextCapitalization.none,
          onSubmitted: (_) => _busy ? null : _unlock(),
          decoration: InputDecoration(
            labelText: _useRecovery ? 'Recovery key' : 'Sync passphrase',
            border: const OutlineInputBorder(),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: scheme.error)),
        ],
        const SizedBox(height: 16),
        if (account.canUnlockWithDevice) ...[
          FilledButton.icon(
            onPressed: _busy ? null : _unlockWithDevice,
            icon: const Icon(Icons.fingerprint),
            label: const Text('Unlock with fingerprint or screen lock'),
          ),
          const SizedBox(height: 8),
        ],
        FilledButton.tonal(
          onPressed: _busy ? null : _unlock,
          child: _busy
              ? const Text('Unlocking... this can take a few seconds')
              : const Text('Unlock'),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _useRecovery = !_useRecovery;
                    _secret.clear();
                    _error = null;
                  }),
          child: Text(_useRecovery ? 'Use my passphrase' : 'Use my recovery key instead'),
        ),
        TextButton(
          onPressed: _busy ? null : account.signOut,
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _AccountSummary extends StatelessWidget {
  const _AccountSummary();

  Future<void> _confirmSignOut(BuildContext context, AccountService account) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'This removes your session and unlocked key from this phone. Your '
          'synced data stays safe in your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok == true) await account.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            child: Text((account.email ?? '?').substring(0, 1).toUpperCase()),
          ),
          title: Text(account.email ?? 'Signed in'),
          subtitle: const Text('Your data is unlocked on this phone'),
        ),
        const SizedBox(height: 8),
        const _Notice(
          icon: Icons.lock_outline,
          title: 'End-to-end encrypted',
          text: 'Your bookmarks, history and passwords are encrypted on this '
              'phone before upload. The server only ever sees ciphertext.',
        ),
        const SizedBox(height: 20),
        const _SecuritySection(),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: () => _confirmSignOut(context, account),
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _SecuritySection extends StatefulWidget {
  const _SecuritySection();

  @override
  State<_SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends State<_SecuritySection> {
  String? _error;

  Future<void> _apply(SecuritySettings next) async {
    final result = await AccountScope.of(context).updateSettings(next);
    if (!mounted) return;
    setState(() => _error = result.ok ? null : result.message);
  }

  static String _label(int minutes) => switch (minutes) {
        0 => 'As soon as I leave the app',
        -1 => 'Never',
        1 => 'After 1 minute',
        _ => 'After $minutes minutes',
      };

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final s = account.settings;
    final scheme = Theme.of(context).colorScheme;
    final enforced = s.rememberKey && s.requireDeviceLock && account.deviceLockSupported;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Security', style: Theme.of(context).textTheme.titleMedium),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Stay unlocked on this phone'),
          subtitle: Text(
            s.rememberKey
                ? 'Your key is kept in the phone\'s secure storage.'
                : 'Off: you enter your passphrase every time the app starts.',
          ),
          value: s.rememberKey,
          onChanged: (v) => _apply(s.copyWith(rememberKey: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Require fingerprint or screen lock'),
          subtitle: Text(
            account.deviceLockSupported
                ? 'Needed to open your synced data after the app locks.'
                : 'This phone has no screen lock set up.',
          ),
          value: s.requireDeviceLock && account.deviceLockSupported,
          onChanged: s.rememberKey
              ? (v) => _apply(s.copyWith(requireDeviceLock: v))
              : null,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: enforced,
          title: const Text('Lock when away'),
          trailing: DropdownButton<int>(
            value: s.autoLockMinutes,
            onChanged: enforced ? (v) => _apply(s.copyWith(autoLockMinutes: v)) : null,
            items: [
              for (final m in SecuritySettings.autoLockChoices)
                DropdownMenuItem(value: m, child: Text(_label(m))),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_error!, style: TextStyle(color: scheme.error)),
          ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
