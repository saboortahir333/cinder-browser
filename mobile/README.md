# Cinder Mobile

Mobile companion project to the Cinder desktop browser (`../cinder-browser`).
Separate codebase, same Supabase project and same end-to-end encrypted data model,
so bookmarks, history, passwords and tabs follow the user between desktop and phone.

```
cinder-mobile/
  apps/cinder_mobile/     Flutter app (Android + iOS), feature-first layout
  packages/cinder_core/   Pure Dart: crypto, sync, models, URL policy (no Flutter)
  backend/                Dart (shelf) service for what Supabase alone should not do
  supabase/               Migrations for mobile-only needs (schema is shared with desktop)
  docs/                   Architecture notes and ADRs
```

## Rules
- **No local storage.** Supabase is the source of truth. Allowed on disk: the auth
  session in Android Keystore / iOS Keychain, and the WebView's own cache.
- **End-to-end encryption.** The server only ever sees ciphertext. Compatible with
  desktop `vault_crypto` (AES-256-GCM, Argon2id, HKDF, same AAD layout).
- **Never commit** Supabase keys, `.env` files or signing keys. Pass the anon key
  with `--dart-define` (see `docs/architecture.md`).
- Shared database schema lives in the desktop repo:
  `../cinder-browser/supabase/001_secure_sync.sql`. Change it there, not here.

## Run
```powershell
cd apps/cinder_mobile
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```
Backend: `cd backend; dart run bin/server.dart`
