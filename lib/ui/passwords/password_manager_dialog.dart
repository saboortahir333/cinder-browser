import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/passwords/password_csv.dart';
import 'package:saboor_browser/passwords/password_generator.dart';
import 'package:saboor_browser/passwords/password_manager.dart';
import 'package:saboor_browser/passwords/password_origin.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/vault_entry.dart';
import 'package:saboor_browser/security/user_verifier.dart';
import 'package:saboor_browser/services/account_service.dart';
import 'package:saboor_browser/services/app_services.dart';
import 'package:saboor_browser/ui/chrome/chrome_widgets.dart';
import 'package:saboor_browser/ui/chrome/cinder_menu.dart';
import 'package:saboor_browser/ui/passwords/password_widgets.dart';

/// Opens the password manager. [initialQuery] pre-fills the search box (the
/// "Manage passwords…" link of the suggestion drop-down passes the site).
Future<void> showPasswordManager(
  BuildContext context, {
  required BrowserPalette palette,
  required PasswordManager manager,
  UserVerifier? verifier,
  String initialQuery = '',
  VoidCallback? onOpenAccount,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PasswordManagerDialog(
      palette: palette,
      manager: manager,
      verifier: verifier ?? UserVerifier(),
      initialQuery: initialQuery,
      onOpenAccount: onOpenAccount,
    ),
  );
}

class _PasswordManagerDialog extends StatefulWidget {
  const _PasswordManagerDialog({
    required this.palette,
    required this.manager,
    required this.verifier,
    required this.initialQuery,
    this.onOpenAccount,
  });

  final BrowserPalette palette;
  final PasswordManager manager;
  final UserVerifier verifier;
  final String initialQuery;
  final VoidCallback? onOpenAccount;

  @override
  State<_PasswordManagerDialog> createState() => _PasswordManagerDialogState();
}

class _PasswordManagerDialogState extends State<_PasswordManagerDialog> {
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  BrowserPalette get _p => widget.palette;
  PasswordManager get _m => widget.manager;
  PasswordVault get _vault => widget.manager.vault;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirmIdentity(String reason) async {
    final result = await widget.verifier.verify(reason);
    if (allowsAction(result)) return true;
    _toast(verifyRefusalMessage(result));
    return false;
  }

  Future<void> _copyPassword(VaultEntry e) async {
    if (!await _confirmIdentity('Copy the saved password for ${PasswordOrigin.label(e.origin)}')) return;
    final ok = await _m.copyPassword(e);
    _toast(ok
        ? 'Password copied. It is removed from the clipboard in 30 seconds.'
        : 'Could not copy the password.');
  }

  Future<void> _copyUsername(VaultEntry e) async {
    await _m.copyUsername(e);
    _toast('User name copied.');
  }

  Future<void> _edit([VaultEntry? entry]) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EntryDialog(
        palette: _p,
        manager: _m,
        entry: entry,
        verifier: widget.verifier,
        initialSite: entry == null ? _suggestSite() : null,
      ),
    );
  }

  String? _suggestSite() {
    final q = _search.text.trim();
    return q.contains('.') && !q.contains(' ') ? q : null;
  }

  // -- import / export -------------------------------------------------------

  Future<void> _import() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Choose the passwords file (.csv) exported from Chrome, Edge, Firefox or another manager',
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    final path = picked?.path;
    if (path == null || !mounted) return;
    CsvImportResult parsed;
    try {
      final file = File(path);
      if (file.lengthSync() > PasswordCsv.maxChars) {
        _toast('That file is too large.');
        return;
      }
      parsed = PasswordCsv.parseImport(utf8.decode(await file.readAsBytes(), allowMalformed: true));
    } catch (_) {
      _toast('Could not read that file.');
      return;
    }
    if (!mounted) return;
    if (!parsed.ok) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _p.chrome,
          surfaceTintColor: Colors.transparent,
          title: const Text("Can't import this file"),
          content: Text(parsed.error ?? 'Unknown problem.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return;
    }
    final done = await showDialog<ImportReport>(
      context: context,
      builder: (_) => _ImportDialog(palette: _p, vault: _vault, parsed: parsed, path: path),
    );
    if (done != null && mounted) {
      final parts = <String>[
        '${done.added} added',
        if (done.replaced > 0) '${done.replaced} replaced',
        if (done.duplicates > 0) '${done.duplicates} already saved',
        if (done.conflicts > 0) '${done.conflicts} kept as they were',
      ];
      _toast('Imported: ${parts.join(', ')}.');
    }
  }

  Future<void> _export() async {
    final count = _vault.loginCount;
    if (count == 0) {
      _toast('There are no saved passwords to export.');
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _p.chrome,
        surfaceTintColor: Colors.transparent,
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFE08A1E), size: 32),
        title: const Text('Export passwords?'),
        content: const Text(
          'The file will contain every saved password as plain text. Anyone who can '
          'open it can read them. Keep it somewhere private and delete it as soon '
          'as you have imported it elsewhere.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Export…')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    if (!await _confirmIdentity('Export all saved passwords')) return;
    final csv = PasswordCsv.export(_vault.logins);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save passwords as',
        fileName: 'Cinder Passwords.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
        mimeType: 'text/csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );
      if (!mounted) return;
      _toast(saved == null ? 'Export cancelled.' : 'Exported $count password${count == 1 ? '' : 's'}.');
    } catch (_) {
      if (mounted) _toast('Could not save the file.');
    }
  }

  Future<void> _generator() async {
    await showPasswordGenerator(context, palette: _p, manager: _m);
  }

  Future<void> _settings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _SettingsDialog(palette: _p, manager: _m),
    );
  }

  // -- build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Dialog(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
          child: ListenableBuilder(
            listenable: Listenable.merge([_vault, AppServices.account, _search]),
            builder: (context, _) {
              final all = _vault.logins;
              final shown = [for (final e in all) if (PasswordVault.matchesQuery(e, _search.text)) e];
              final reused = _vault.reusedPasswordIds;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.key_rounded, color: p.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Passwords', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: p.ink)),
                      ),
                      CinderMenuButton<String>(
                        tooltip: 'More',
                        palette: p,
                        icon: Icon(Icons.more_vert_rounded, color: p.ink),
                        onSelected: (v) {
                          switch (v) {
                            case 'import':
                              unawaited(_import());
                            case 'export':
                              unawaited(_export());
                            case 'generate':
                              unawaited(_generator());
                            case 'settings':
                              unawaited(_settings());
                          }
                        },
                        entries: () => const [
                          CinderMenuItem(value: 'import', icon: Icons.file_upload_outlined, label: 'Import passwords…'),
                          CinderMenuItem(value: 'export', icon: Icons.file_download_outlined, label: 'Export passwords…'),
                          CinderMenuItem(value: 'generate', icon: Icons.password_rounded, label: 'Password generator'),
                          CinderMenuDivider(),
                          CinderMenuItem(value: 'settings', icon: Icons.settings_outlined, label: 'Settings'),
                        ],
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _syncNote(p),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          autofocus: widget.initialQuery.isEmpty,
                          style: TextStyle(color: p.ink, fontSize: 14),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Search passwords',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () => unawaited(_edit()),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: all.isEmpty
                        ? _empty(p)
                        : shown.isEmpty
                        ? Center(child: Text('No passwords match "${_search.text.trim()}".', style: TextStyle(color: p.muted)))
                        : ListView.separated(
                            itemCount: shown.length,
                            separatorBuilder: (_, _) => Divider(height: 1, color: p.divider.withValues(alpha: 0.5)),
                            itemBuilder: (context, i) => _row(p, shown[i], reused.contains(shown[i].id)),
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${all.length} saved password${all.length == 1 ? '' : 's'}',
                    style: TextStyle(color: p.muted, fontSize: 11.5),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _syncNote(BrowserPalette p) {
    final account = AppServices.account;
    final (IconData icon, String text, Color? color, String? action) = switch (account.state) {
      _ when !_vault.isPersistent => (
        Icons.warning_amber_rounded,
        'Windows secure storage is not available, so passwords are kept in memory only and are lost when Cinder closes.',
        const Color(0xFFE08A1E),
        null,
      ),
      AccountState.unlocked => (
        Icons.lock_rounded,
        'Synced with your Cinder account, end-to-end encrypted: only your devices can read them.',
        null,
        null,
      ),
      AccountState.locked => (
        Icons.lock_outline_rounded,
        'Sync is locked on this device. Unlock it to sync your passwords.',
        null,
        'Unlock',
      ),
      AccountState.needsVaultSetup => (
        Icons.cloud_off_outlined,
        'Finish setting up sync to keep your passwords on all your devices.',
        null,
        'Set up',
      ),
      AccountState.guest => (
        Icons.shield_outlined,
        'Saved on this device only and protected by Windows. Sign in to sync them end-to-end encrypted.',
        null,
        'Sign in',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color ?? p.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color ?? p.muted, fontSize: 12))),
            if (action != null && widget.onOpenAccount != null)
              TextButton(onPressed: widget.onOpenAccount, child: Text(action)),
          ],
        ),
        if (_vault.loadProblem != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${_vault.loadProblem} A copy was kept aside. If you sync, your passwords come back from your account.',
              style: const TextStyle(color: Color(0xFFD70022), fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _empty(BrowserPalette p) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.key_off_outlined, size: 52, color: p.soft),
          const SizedBox(height: 12),
          Text('No saved passwords yet', style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            'Sign in to a site and Cinder will offer to save it.',
            style: TextStyle(color: p.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => unawaited(_import()),
            icon: const Icon(Icons.file_upload_outlined, size: 18),
            label: const Text('Import from Chrome, Edge or Firefox'),
          ),
        ],
      ),
    );
  }

  Widget _row(BrowserPalette p, VaultEntry e, bool reused) {
    final weak = PasswordStrengthMeter.evaluate(e.password).strength == PasswordStrength.weak;
    return InkWell(
      onTap: () => unawaited(_edit(e)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            SiteGlyph(host: PasswordOrigin.hostOf(e.origin), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PasswordOrigin.label(e.origin),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  Text(
                    e.username.isEmpty ? 'No user name' : e.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (weak) _badge('Weak', kStrengthWeak),
            if (reused) _badge('Reused', kStrengthFair),
            IconButton(
              tooltip: 'Copy user name',
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              onPressed: e.username.isEmpty ? null : () => unawaited(_copyUsername(e)),
              icon: const Icon(Icons.person_outline_rounded),
            ),
            IconButton(
              tooltip: 'Copy password',
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_copyPassword(e)),
              icon: const Icon(Icons.content_copy_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
    margin: const EdgeInsets.only(right: 6),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}

// -----------------------------------------------------------------------------

class _EntryDialog extends StatefulWidget {
  const _EntryDialog({
    required this.palette,
    required this.manager,
    required this.verifier,
    this.entry,
    this.initialSite,
  });

  final BrowserPalette palette;
  final PasswordManager manager;
  final UserVerifier verifier;
  final VaultEntry? entry;
  final String? initialSite;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final TextEditingController _site = TextEditingController(
    text: widget.entry != null ? '${widget.entry!.origin}/' : (widget.initialSite ?? ''),
  );
  late final TextEditingController _user = TextEditingController(text: widget.entry?.username ?? '');
  late final TextEditingController _pass = TextEditingController(text: widget.entry?.password ?? '');
  late final TextEditingController _note = TextEditingController(text: widget.entry?.note ?? '');
  String? _error;

  BrowserPalette get _p => widget.palette;
  PasswordVault get _vault => widget.manager.vault;

  @override
  void dispose() {
    _site.dispose();
    _user.dispose();
    _pass.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<bool> _verify(String reason) async {
    final result = await widget.verifier.verify(reason);
    if (allowsAction(result)) return true;
    if (mounted) setState(() => _error = verifyRefusalMessage(result));
    return false;
  }

  void _save() {
    final origin = PasswordOrigin.fromLoose(_site.text);
    if (origin == null) {
      setState(() => _error = 'Enter the web address of the site, for example example.com.');
      return;
    }
    if (_pass.text.isEmpty) {
      setState(() => _error = 'Enter a password.');
      return;
    }
    final entry = widget.entry;
    if (entry == null) {
      final r = _vault.save(origin: origin, username: _user.text.trim(), password: _pass.text, note: _note.text);
      if (r.outcome == SaveOutcome.full) {
        setState(() => _error = 'You have reached the limit of ${PasswordVault.maxLogins} saved passwords.');
        return;
      }
      if (r.outcome == SaveOutcome.rejected) {
        setState(() => _error = 'That could not be saved. Check the address and the lengths.');
        return;
      }
    } else {
      final updated = _vault.update(
        entry.id,
        origin: origin,
        username: _user.text.trim(),
        password: _pass.text,
        note: _note.text,
      );
      if (updated == null) {
        setState(() => _error = 'A password for this site and user name is already saved.');
        return;
      }
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final entry = widget.entry!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _p.chrome,
        surfaceTintColor: Colors.transparent,
        title: const Text('Delete this password?'),
        content: Text(
          'The password for ${PasswordOrigin.label(entry.origin)} will be deleted'
          '${AppServices.account.state == AccountState.unlocked ? ' from this device and your account' : ''}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      _vault.delete(entry.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final entry = widget.entry;
    return AlertDialog(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      title: Text(entry == null ? 'Add password' : 'Edit password', style: TextStyle(color: p.ink)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _site,
                autofocus: entry == null,
                autocorrect: false,
                style: TextStyle(color: p.ink, fontSize: 14),
                decoration: const InputDecoration(labelText: 'Website', isDense: true, border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _user,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: p.ink, fontSize: 14),
                decoration: const InputDecoration(labelText: 'User name', isDense: true, border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              SecretTextField(
                palette: p,
                controller: _pass,
                onChanged: (_) => setState(() {}),
                beforeShow: entry == null ? null : () => _verify('Show the saved password'),
                trailing: [
                  IconButton(
                    tooltip: 'Generate a strong password',
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    onPressed: () async {
                      final chosen = await showPasswordGenerator(context, palette: p, manager: widget.manager);
                      if (chosen != null) setState(() => _pass.text = chosen);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              PasswordStrengthBar(palette: p, password: _pass.text),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                maxLines: 2,
                style: TextStyle(color: p.ink, fontSize: 14),
                decoration: const InputDecoration(labelText: 'Note', isDense: true, border: OutlineInputBorder()),
              ),
              if (entry != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Last changed ${_date(entry.updatedAt)}',
                  style: TextStyle(color: p.muted, fontSize: 11.5),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 12.5)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (entry != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
            onPressed: _delete,
            child: const Text('Delete'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  static String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}

// -----------------------------------------------------------------------------

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({
    required this.palette,
    required this.vault,
    required this.parsed,
    required this.path,
  });

  final BrowserPalette palette;
  final PasswordVault vault;
  final CsvImportResult parsed;
  final String path;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  bool _replace = false;
  bool _deleteFile = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final parsed = widget.parsed;
    final preview = widget.vault.previewImport(parsed.logins, replaceConflicts: _replace);
    final skipped = <String>[
      if (parsed.skippedBadSite > 0) '${parsed.skippedBadSite} not web sites (apps or notes)',
      if (parsed.skippedNoPassword > 0) '${parsed.skippedNoPassword} without a password',
      if (parsed.skippedTooLong > 0) '${parsed.skippedTooLong} too long',
    ];
    Widget line(String text, {bool bold = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(text, style: TextStyle(color: p.ink, fontSize: 13.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
    );
    return AlertDialog(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      title: Text('Import ${parsed.logins.length} password${parsed.logins.length == 1 ? '' : 's'}?', style: TextStyle(color: p.ink)),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line('Found in a ${parsed.format} file with ${parsed.rows} row${parsed.rows == 1 ? '' : 's'}.'),
            const SizedBox(height: 6),
            line('${preview.added} will be added', bold: true),
            if (preview.duplicates > 0) line('${preview.duplicates} are already saved'),
            if (preview.conflicts > 0) line('${preview.conflicts} are saved with a different password and will be kept as they are'),
            if (preview.replaced > 0) line('${preview.replaced} saved passwords will be replaced'),
            if (preview.overLimit > 0) line('${preview.overLimit} do not fit: the limit is ${PasswordVault.maxLogins}'),
            if (skipped.isNotEmpty) line('Skipped: ${skipped.join(', ')}'),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _replace,
              onChanged: _busy ? null : (v) => setState(() => _replace = v ?? false),
              title: const Text('Replace saved passwords that differ'),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteFile,
              onChanged: _busy ? null : (v) => setState(() => _deleteFile = v ?? false),
              title: const Text('Delete the file afterwards'),
              subtitle: const Text('It holds your passwords as plain text.'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy || parsed.logins.isEmpty
              ? null
              : () async {
                  setState(() => _busy = true);
                  final report = widget.vault.importLogins(parsed.logins, replaceConflicts: _replace);
                  if (_deleteFile) await _wipeFile(widget.path);
                  if (context.mounted) Navigator.pop(context, report);
                },
          child: const Text('Import'),
        ),
      ],
    );
  }

  /// Overwrites the file with zeros before deleting it (best effort: SSDs and
  /// backups can still hold older copies).
  static Future<void> _wipeFile(String path) async {
    try {
      final file = File(path);
      final length = file.lengthSync();
      await file.writeAsBytes(Uint8List(length), flush: true);
      await file.delete();
    } catch (_) {}
  }
}

// -----------------------------------------------------------------------------

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog({required this.palette, required this.manager});

  final BrowserPalette palette;
  final PasswordManager manager;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final vault = manager.vault;
    return AlertDialog(
      backgroundColor: p.chrome,
      surfaceTintColor: Colors.transparent,
      title: Text('Password settings', style: TextStyle(color: p.ink)),
      content: SizedBox(
        width: 440,
        child: ListenableBuilder(
          listenable: vault,
          builder: (context, _) {
            final never = vault.neverSaveSites;
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Offer to save passwords'),
                    subtitle: const Text('Ask after you sign in to a site.'),
                    value: vault.offerToSave,
                    onChanged: (v) => vault.offerToSave = v,
                  ),
                  const SizedBox(height: 8),
                  Text('Sites that never save passwords', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  if (never.isEmpty)
                    Text('None.', style: TextStyle(color: p.muted, fontSize: 12.5))
                  else
                    for (final e in never)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: SiteGlyph(host: PasswordOrigin.hostOf(e.origin), size: 22),
                        title: Text(PasswordOrigin.label(e.origin)),
                        trailing: IconButton(
                          tooltip: 'Offer to save passwords here again',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => vault.setNeverSave(e.origin, false),
                        ),
                      ),
                  const Divider(height: 28),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
                    onPressed: vault.loginCount == 0
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: p.chrome,
                                surfaceTintColor: Colors.transparent,
                                title: const Text('Delete all saved passwords?'),
                                content: Text(
                                  'All ${vault.loginCount} saved passwords will be deleted'
                                  '${AppServices.account.state == AccountState.unlocked ? ' from this device and from your account on every device' : ''}. '
                                  'This cannot be undone.',
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                  FilledButton(
                                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Delete all'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) vault.deleteAllLogins();
                          },
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Delete all saved passwords…'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
