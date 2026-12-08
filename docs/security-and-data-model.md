# Cinder: data model and security design

## Principle
All user-owned data lives in the user's Supabase account, **end-to-end
encrypted on the device first**. The only things written to local disk are the
minimum the platform requires (inventory below). Guests (not signed in) keep
everything in memory only.

## Local data inventory (everything that touches disk)
| Data | Where | Why it must be local |
|---|---|---|
| Supabase session (refresh token) | OS secret store (Windows DPAPI via `lib/security/dpapi_secret_store.dart`) | Keeps the user signed in |
| Vault master key (optional cache) | OS secret store | Avoids retyping the sync passphrase each launch; cleared on sign-out |
| WebView2 profile (cookies, cache, site storage) | default folder / `%LOCALAPPDATA%\Cinder\Profiles\<id>\WebView2` | The Chromium engine cannot run without it |
| Private-window profile | `%TEMP%\cinder-private-<16 hex>` | Same; locked while open, deleted on exit, swept if a crash leaves it |
| Unpacked extension registry (folder paths) | SharedPreferences | Extension files are per-device by nature |
| Downloaded files | user-chosen folder | They are the user's files |

Not stored locally: history, bookmarks, searches, open tabs / session, closed
tabs, zoom levels, search-engine choice, theme, wallpaper, shortcuts, download
history, profile list.

## Cloud storage (Supabase)
* `synced_records` - one row per record: `ciphertext` + opaque `record_id`.
* `user_keys` - Argon2id parameters + the **wrapped** master key (and a second
  copy wrapped by the recovery key). No passphrase, no plaintext key.
* Every policy: `TO authenticated USING (user_id = auth.uid())`. `anon` has no
  access. Legacy tables are locked (deny-by-default) by `supabase/001_secure_sync.sql`.

## Cryptography (`lib/security/vault_crypto.dart`)
* Master key: 256 random bits per account, generated on device.
* KEK: Argon2id, **64 MiB, t=3, p=1** for new vaults (about 0.4 s on a current
  PC; RFC 9106's reduced-memory setting). The settings are stored with the
  bundle. Ceilings (256 MiB, 10 passes) stop a hostile server forcing huge
  parameters; the floors stay at the old default (19 MiB, t=2) so older vaults
  still open.
* Older vaults are upgraded automatically: after a successful passphrase unlock
  the key is re-wrapped under the same passphrase with a fresh salt and the
  current settings (`upgradeStoredKdf`, `lib/security/kdf_upgrade.dart`). It runs
  in the background, works on a copy of the key, checks the new wrapping before
  saving, and saves only if the stored copy has not changed meanwhile (so it can
  never overwrite a passphrase change from another device). If anything fails
  the vault is left exactly as it was and is retried at the next unlock.
  Unlocking with the recovery key does not upgrade (there is no passphrase).
* Records: AES-256-GCM, random 96-bit nonce, per-kind subkey via HKDF.
  AAD = user id | profile | kind | record id, so ciphertext cannot be moved
  between rows, kinds, profiles or users.
* Record ids: HMAC-SHA256 under a master-key subkey, so the server cannot test
  "did this user visit X".
* Recovery key: **256 random bits** for new vaults, shown once (13 groups of 4
  in Crockford base32, on four lines on screen; 52 characters, the last one
  carrying 1 key bit and 4 zero padding bits, which must be zero when typed
  back). Case, spaces, line breaks and `O`/`I`/`L` look-alikes are accepted.
  The key is expanded with HKDF-SHA-256 into the wrapping key.
  Forgetting both the passphrase and the recovery key means the data is
  unrecoverable by design.
* Vaults made earlier have a **160-bit** recovery key (32 characters). It still
  works exactly as before: the entry field accepts both lengths, and a golden
  vault made by the old code is part of the tests. An older vault keeps its
  160-bit key until the user replaces it (below).
* **Replacing the recovery key** (account dialog, signed in and unlocked,
  *Replace recovery key…*): a new 256-bit key is made and shown first, and
  **nothing is stored until the user ticks "I have saved my recovery key" and
  confirms** (`PendingRecoveryKey`, `lib/security/recovery_rotation.dart`).
  Closing the window instead changes nothing and the old key keeps working.
  On confirm only the `recovery_wrapped_master_key` column is updated, and only
  if it is still the value the new key was made against, so it cannot undo a
  passphrase change made on another device, and a lost race is reported rather
  than overwritten. The master key is copied before the slow work and the new
  wrapping is opened again before it is offered, so a sign-out in the middle
  cannot make it wrap a wiped key. The old key stops working the moment the new
  one is stored.
* Sync passphrase rules (`validatePassphrase`, applied only when a passphrase is
  *chosen*, never when one is typed to unlock, so vaults made under looser
  rules keep opening): 12-256 characters, not a single repeated character, not
  a known weak one, not containing the e-mail name, and an estimated strength of
  at least 36 bits (`lib/security/passphrase_strength.dart`). The estimate is a
  heuristic: a phrase of words counts about 2 bits a character, letters only 3,
  mixed characters 80% of their character set, with repeats, runs (`abcd`,
  `4321`), keyboard walks, repeating units and well-known fragments given little
  credit. It turns away the obviously weak; it cannot see a famous quote or a
  lyric, and 12 truly random lowercase letters score only as "just acceptable".
  The strength meter in the dialog shows the level in words and is advice only.

### What the server can still see (metadata)
Row counts per kind, ciphertext sizes, write timing, and the account e-mail.
It cannot read URLs, titles, tabs, searches or settings values.

## Web traffic and quantum-resistant encryption

Pages are loaded by the Microsoft Edge WebView2 Runtime (Chromium). Chrome and
Edge offer the hybrid **X25519MLKEM768** key exchange (ML-KEM, FIPS 203) for TLS
by default from version **131**, so a recorded connection to a server that also
supports it cannot be decrypted later by a quantum computer. WebView2 shares
Edge's engine, so Cinder relies on the installed runtime being that new; whether
a given connection really negotiated it is not checked.

* At start (Windows only) Cinder reads the runtime version once
  (`WebviewController.getWebViewVersion`, logic in
  `lib/security/webview_runtime.dart`). If it is older than 131 a notice appears
  after a few seconds (queued behind other notices, with an **Update** button that
  opens Microsoft's WebView2 page): the runtime is also missing every security
  fix since, which matters on its own.
* Nothing is shown when the version is fine, cannot be read, or the runtime is
  missing (that case has its own message). The check never blocks or throws and
  stores nothing, so the notice returns on every start until the runtime is
  updated.
* **Not covered:** Cinder's own requests from Dart (sync to Supabase, favicons,
  weather, filter lists) use Dart's TLS stack, which is not known to offer a
  post-quantum key exchange (not verified; the server would also have to
  support it). The sync data itself does not depend on it (see Cryptography above:
  it is end-to-end encrypted with symmetric keys), but account tokens and
  metadata are exposed to a harvest-now-decrypt-later attacker.

## Browser hardening implemented
* `UrlPolicy` is the single gate for every address: default-deny scheme
  allowlist (http/https only; `file:` and `view-source:` only from trusted
  sources); `javascript:`, `data:`, `blob:`, `ms-msdt:`, `search-ms:` etc.
  blocked; control/bidi/zero-width characters stripped; `user:pass@host`
  blocked; IDN shown as punycode, mixed-script hosts flagged; length caps.
* Saved sessions / history / bookmarks are re-validated on load (cloud data is
  treated as untrusted); titles are sanitised.
* Page -> shell messages (context menu) are type/range/size checked.
* Find-in-page embeds the query only as a JSON literal; results parsed
  defensively.
* DevTools port is random per launch (was fixed `9222`) and loopback-only.
* Profile ids are `[a-z0-9_-]{1,32}` (no path traversal); private-dir deletion
  only ever targets a strictly named, non-link directory inside `%TEMP%`.

## One-time setup you must do
1. Run `supabase/001_secure_sync.sql` in the Supabase SQL editor.
2. Authentication -> Providers: enable Email, "Confirm email" ON, minimum
   password length 12, leaked-password protection ON, CAPTCHA/rate limits ON.
3. Do **not** run the old `supabase_*.sql` files (they are marked as unsafe).
4. Rotate the anon key if you ever shared builds before this fix (the old open
   policies exposed all data to anyone holding the key).

## Known limits / follow-ups
* Shell shortcuts (Ctrl+F, Ctrl+T, ...) only fire while Flutter has focus, not
  while the web page has native keyboard focus (pre-existing plugin behaviour).
* Tab "mute" and audio indicators, picture-in-picture and window fullscreen are
  not implemented yet.
* Page-initiated downloads and extensions still need their own threat review.
* DevTools on a random loopback port is a convenience trade-off; a hardened
  build should disable it.
* Not yet covered by tests: the Flutter UI wiring (sign-in dialog, tab-strip
  drag reorder) and the native C++ change were not exercised in a running app.
