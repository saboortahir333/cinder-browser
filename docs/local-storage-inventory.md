# Local storage inventory

Goal (from the product owner): nothing is kept on the PC from day 1; everything lives in the Supabase cloud database, unless local storage is truly critical.

This is a survey of what Cinder writes to disk today, read from the source. Nothing was changed. "Proposal" is a recommendation that needs a decision before any migration.

## Already cloud-only or memory-only

| Data | Where it lives | Notes |
|---|---|---|
| Bookmarks, history, search history, downloads list | Memory + encrypted Supabase records (`bookmark`, `history`, `search`, `download` kinds) | No local copy. |
| Preferences (theme, wallpaper choice, shortcuts, toolbar, shield switches, compat mode, ...) | `PrefsStore`: memory + one cloud record `setting/prefs` | `SharedPreferences` is no longer used anywhere in `lib/`. Guests get defaults every launch. |
| Open tabs / session snapshot, per-site zoom, profiles list, search engine, site permissions, saved passwords (synced copy) | Memory + cloud (`session`, `zoom`, `profile`, `setting/search`, `sitepermission`, `password`) | |
| Cookie list in the site panel | Memory only, dropped when the panel closes | Values never read. Checked by `test/cookie_summary_test.dart`. |
| Security state, certificate details | Memory only | |

## Still written to disk

| # | Store | Path | What it holds | Written by | Proposal |
|---|---|---|---|---|---|
| 1 | WebView2 profile | `%LOCALAPPDATA%\Cinder\Profiles\<id>\WebView2` (named profile), `%LOCALAPPDATA%\flutter_webview_windows\<exe>` (default profile), random temp folder (private window) | Cookies, cache, IndexedDB, localStorage, service workers, site data | WebView2 engine itself | **Must stay local.** The engine requires a user-data folder. Private windows already use a temp folder deleted on exit (with stale-folder sweep). Option to reduce footprint: run every window with the private-style temp profile and wipe on exit, which loses logins between launches (a product decision). Never sync raw cookies to the cloud: that is account-takeover material. |
| 2 | Supabase session (refresh token) | DPAPI-protected blob under `%LOCALAPPDATA%\Cinder\...` (`dpapi_secret_store.dart`) | Signed-in session | `SecureSupabaseStorage` | **Must stay local**, it is the key to reach the cloud. Already OS-protected. Optional: "ask me every launch" mode (memory only). |
| 3 | Vault master key cache | Same DPAPI store, key `cinder.vault.mk.<user>` | Unwrapped vault key so the sync passphrase is not asked each launch | `MasterKeyCache` | **Must stay local, but make optional.** Offer "ask for the passphrase every launch" (memory only). |
| 4 | Password vault file | `%LOCALAPPDATA%\Cinder\vault\passwords-<profile>.cpv` | AES-256-GCM sealed passwords (offline copy of the cloud records), `.unreadable-<stamp>` quarantine files | `password_vault.dart` | **Candidate for cloud-only.** The cloud copy already exists (`password_sync.dart`). Moving to memory + cloud means passwords are unavailable offline and on first launch with no network. Recommendation: keep only if offline autofill matters; otherwise drop the file. Needs your decision. |
| 5 | Filter lists cache | `%LOCALAPPDATA%\Cinder\filters` | EasyList, EasyPrivacy, malware host file (public data) | `filter_lists.dart` | **In-memory.** Public data, refetched weekly. Cost: a download at every launch (a few MB) and a built-in fallback list offline. Or keep one copy in Supabase Storage as a mirror. |
| 6 | Extensions | `%LOCALAPPDATA%\Cinder\Extensions\<profile>\` : versioned content dirs, `meta.json`, `.staging`, `data/` | Unpacked extension code and its metadata | `extension_manager.dart` | **Must stay local while installed** (WebView2 loads extensions from a folder). Keep the list and meta in the cloud (`extension` kind) and re-unpack on a new PC. |
| 7 | Extension storage | per-extension `storage.json`, and `_local` JSON written by the popup bridge | `chrome.storage.local` contents | `extension_runtime.dart`, `popup_bridge.dart` | **Cloud** (size-capped per extension) or memory only. Needs a decision since extension data can be large. |
| 8 | Private-window temp profile | `%TEMP%\cinder-private-<16 hex>` plus lock file | Private session engine data | `ProfilePaths` | Already ephemeral: deleted on exit, stale ones swept. Keep. |
| 9 | Profile lock files | inside each profile folder | Single-instance lock | `ProfileRegistry` | Must stay local (zero-byte lock). |
| 10 | User files | Downloads folder (`download_paths.dart`); CSV export from the password manager (plaintext wiped helper) | Files the user explicitly chose to save | file picker | Out of scope: this is the user's file, not app state. The CSV export is plaintext by the user's choice. |
| 11 | Wallpaper from a local file | Only the **path** is stored (in prefs, in the cloud); the image stays where the user put it | A path string | `appearance.wallpaperFilePath` | Fine. The path is meaningless on another PC. Optional: do not sync it. |
| 12 | Perf diagnostics | `CINDER_PERF_DUMP` report file; HUD report under temp | Timing numbers | `perf_hud.dart`, `main.dart:939` | Only when an env var is set. Fine; never on by default. |
| 13 | C++ runner and Rust adblock | none found | | | The runner and the Rust crate write nothing themselves. The vendored plugin only picks the WebView2 folder. |

## What this means

- The cloud-only goal is already met for every piece of **user data the app owns**, except the passwords file (4), extension data (6, 7), and filter lists (5).
- Four things cannot be removed: the engine profile (1), the Supabase session (2), the extension code folder (6), and the lock files (9). Of those, 2 and 3 can be made opt-out (memory only), and 1 can be made ephemeral at the cost of logins.

## Decisions needed

1. **Offline passwords (4):** keep the sealed local file, or go memory + cloud only?
2. ~~**Stay signed in (2, 3)**~~ **Decided and built:** both stay in DPAPI by default, and Menu > Account > "Ask every time I open Cinder" makes both memory-only (deletes them at once; switching it off writes them again). The choice is saved in the encrypted cloud preferences (`security.askEveryLaunch`), so it is known only after unlock: a session written while the vault was still locked is deleted at that moment, and sign-out resets to the default. See `lib/security/stay_signed_in.dart`, `test/stay_signed_in_test.dart`.
3. ~~**Browser logins (1)**~~ **Decided and built:** the persistent engine profile stays by default (websites keep you logged in). Menu > Account > "Clear website logins when Cinder closes" deletes the engine folder (cookies, cache, site storage) at exit. The choice is saved in the encrypted cloud preferences (`security.clearEngineDataOnExit`), is kept for the rest of the run after a sign-out, and never applies to private windows (already ephemeral). Only the two exact engine folders can be deleted (`ProfilePaths.isEngineDataDir`). Limits: it runs from the app's exit request, so a crash or a killed process leaves the folder until the next clean exit; guests have no saved choice and keep the default; the exit hook and the real WebView2 file release are not yet checked on Windows. See `lib/services/engine_data_policy.dart`, `test/engine_data_clear_test.dart`.
4. **Filter lists (5):** memory only with a launch-time download, or a Supabase Storage mirror?
5. **Extension data (7):** cloud with a size cap, or memory only?

## Stale doc

`docs/implementation-status.md` still says "SharedPreferences for local settings". That is out of date: `PrefsStore` replaced it (memory + cloud).
