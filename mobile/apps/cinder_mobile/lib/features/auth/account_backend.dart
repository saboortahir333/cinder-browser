import 'package:supabase_flutter/supabase_flutter.dart';

/// Result of a sign-in or sign-up call. Messages are deliberately generic so
/// the app never reveals whether an e-mail address already has an account.
class AuthOutcome {
  const AuthOutcome.ok({this.needsEmailConfirmation = false})
      : ok = true,
        message = null;
  const AuthOutcome.fail(this.message)
      : ok = false,
        needsEmailConfirmation = false;

  final bool ok;
  final bool needsEmailConfirmation;
  final String? message;
}

/// Everything [AccountService] needs from the server, kept small so the
/// service can be tested without one.
abstract class AccountBackend {
  String? get userId;
  String? get email;

  Future<AuthOutcome> signUp(String email, String password);
  Future<AuthOutcome> signIn(String email, String password);
  Future<void> signOut();

  /// The user's `user_keys` row (wrapped keys only), or null if none yet.
  Future<Map<String, dynamic>?> fetchKeyRow(String userId);
  Future<void> insertKeyRow(Map<String, dynamic> row);

  /// Replaces the row only if it still holds [previousWrappedKey], so an
  /// upgrade can never overwrite a passphrase change made on another device.
  Future<bool> replaceKeyRow({
    required String userId,
    required String previousWrappedKey,
    required Map<String, dynamic> row,
  });
}

class SupabaseAccountBackend implements AccountBackend {
  SupabaseAccountBackend(this._client);

  final SupabaseClient _client;

  @override
  String? get userId => _client.auth.currentUser?.id;

  @override
  String? get email => _client.auth.currentUser?.email;

  @override
  Future<AuthOutcome> signUp(String email, String password) async {
    try {
      final res = await _client.auth.signUp(email: email, password: password);
      return AuthOutcome.ok(needsEmailConfirmation: res.session == null);
    } on AuthException catch (e) {
      return AuthOutcome.fail(_friendly(e));
    } catch (_) {
      return const AuthOutcome.fail('Could not reach the server.');
    }
  }

  @override
  Future<AuthOutcome> signIn(String email, String password) async {
    try {
      final res = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (res.user == null) return const AuthOutcome.fail('Sign-in failed.');
      return const AuthOutcome.ok();
    } on AuthException catch (e) {
      return AuthOutcome.fail(_friendly(e));
    } catch (_) {
      return const AuthOutcome.fail('Could not reach the server.');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (_) {
      // The session is dropped locally even if the network call fails.
    }
  }

  @override
  Future<Map<String, dynamic>?> fetchKeyRow(String userId) {
    return _client.from('user_keys').select().eq('user_id', userId).maybeSingle();
  }

  @override
  Future<void> insertKeyRow(Map<String, dynamic> row) async {
    await _client.from('user_keys').insert(row);
  }

  @override
  Future<bool> replaceKeyRow({
    required String userId,
    required String previousWrappedKey,
    required Map<String, dynamic> row,
  }) async {
    final rows = await _client
        .from('user_keys')
        .update({...row, 'updated_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', userId)
        .eq('wrapped_master_key', previousWrappedKey)
        .select('user_id');
    return rows.isNotEmpty;
  }

  static String _friendly(AuthException e) {
    final code = e.code ?? '';
    if (code == 'weak_password') {
      return 'That password is too weak or appears in a data breach.';
    }
    if (code == 'over_request_rate_limit' || code == 'over_email_send_rate_limit') {
      return 'Too many requests. Please wait and try again.';
    }
    if (code == 'email_not_confirmed') {
      return 'Please confirm your e-mail address first.';
    }
    // Same message for a wrong password and an unknown account.
    return 'E-mail or password is incorrect.';
  }
}
