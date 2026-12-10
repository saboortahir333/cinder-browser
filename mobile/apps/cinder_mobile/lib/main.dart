import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'features/auth/account_backend.dart';
import 'features/auth/account_service.dart';
import 'features/auth/device_security.dart';
import 'features/auth/secret_store.dart';
import 'features/welcome/welcome_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final secrets = KeystoreSecretStore();
  AccountBackend? backend;
  if (AppConfig.isConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(
        // The session lives in Keystore / Keychain, never in a plaintext
        // preferences file.
        localStorage: SecureSupabaseStorage(secrets),
        detectSessionInUri: false,
      ),
    );
    backend = SupabaseAccountBackend(Supabase.instance.client);
  }

  final account = AccountService(
    backend: backend,
    secrets: secrets,
    authenticator: LocalDeviceAuthenticator(),
  );
  runApp(CinderApp(account: account, welcome: WelcomeStore(secrets)));
  // Resolved after the first frame so a slow or missing network never delays
  // the browser opening; the account simply shows as signed out until done.
  unawaited(account.restore());
}
