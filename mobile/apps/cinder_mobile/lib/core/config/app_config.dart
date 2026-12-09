/// Build-time settings. Nothing secret is stored in source: pass the project
/// address and the public (anon / publishable) key when building:
///
/// ```
/// flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///             --dart-define=SUPABASE_ANON_KEY=...
/// ```
///
/// Without them the browser still works; account and sync are simply off.
class AppConfig {
  AppConfig._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get isConfigured => isValidUrl(supabaseUrl) && supabaseAnonKey.isNotEmpty;

  /// Only https project addresses are accepted, so a typo or a tampered build
  /// setting can never send credentials over plain http.
  static bool isValidUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}
