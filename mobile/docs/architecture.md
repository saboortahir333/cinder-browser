# Cinder Mobile: architecture (initial structure)

## Layers
- **App (`apps/cinder_mobile`)**: Flutter UI. Feature folders under `lib/features/`
  (browser, tabs, address_bar, newtab, bookmarks, history, downloads, passwords,
  settings, sync, auth). `lib/engine/` wraps the platform WebView behind one
  interface (system WebView on Android, WKWebView on iOS). `lib/core/` holds
  config, theme, routing and dependency wiring.
- **Core (`packages/cinder_core`)**: no Flutter imports. Crypto, record sync,
  models, URL policy, search engines. To be extracted/ported from desktop
  (`lib/security/vault_crypto.dart`, `lib/services/cloud_store.dart`,
  `lib/browser/url_policy.dart`, `lib/browser/search_engines.dart`) and later
  shared by both apps.
- **Backend (`backend`)**: Dart shelf service. Not needed for basic sync (Supabase
  Auth + RLS cover it). Planned uses: filter-list and safe-browsing cache, update
  check, send-tab push, rate limiting.
- **Database**: Supabase. Tables `synced_records` and `user_keys` are shared with
  desktop. Mobile-only tables go in `supabase/migrations/`.

## Mobile differences from desktop
- No CDP request filter: ad blocking uses Android `shouldInterceptRequest` and iOS
  content-blocker rules, fed by the same Rust `adblock` lists.
- DPAPI / Windows Hello become Keystore/Keychain and biometrics.
- No extensions in v1.

## Config
Pass secrets at build time, never in source:
`--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`

## First milestones (proposal, not agreed)
1. WebView with tabs, address bar, navigation.
2. Auth + unlock vault (shared crypto in `cinder_core`).
3. Bookmarks and history sync.
4. Ad blocking, HTTPS-only, passwords.
