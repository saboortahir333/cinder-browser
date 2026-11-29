# Passwords and autofill

Cinder saves the logins you type, fills them back in, makes strong passwords,
imports from Chrome / Edge / Firefox CSV files, and syncs them between your
PCs. Everything is encrypted before it is stored or uploaded; the server never
holds anything readable.

This page is the design. The attacker-by-attacker view is in
[`threat-model.md`](threat-model.md); the code is in `lib/passwords/`,
`lib/ui/passwords/` and `lib/security/`.

## What you get

| Feature | How it behaves |
|---|---|
| **Save** | After a sign-in that worked, a bubble under the address bar offers *Save* / *Update* / *Not now* / *Never* (never offer for this site). Nothing is saved without a click. |
| **Fill** | Click a user name or password field on a site you have saved logins for: a drop-down lists them (newest used first, at most five, *Manage passwords…* at the end). Arrow keys and Enter work. Nothing is filled until you choose a line. |
| **Generate** | In a new-password field the drop-down offers *Suggest strong password*; it fills the password and its confirmation field and offers to save it when you submit. The same generator is in the manager. |
| **Manager** | Menu → *Passwords*: search, add, edit, delete, copy, show, import, export, settings. A key icon in the address bar opens the logins of the current site. |
| **Import / export** | Chrome, Edge, Firefox, Bitwarden, 1Password-style CSV (columns are recognised by name). Export writes a plain-text CSV after a warning and a Windows Hello check. |
| **Sync** | Signed-in users get their logins on every device, end-to-end encrypted (below). Guests keep them on this PC only. |
| **Private windows** | No manager at all: nothing is saved, offered or filled. |

## Where things live

| Thing | Place |
|---|---|
| Vault file | `%LOCALAPPDATA%\Cinder\vault\passwords-<profile>.cpv` |
| Vault file key | 256 random bits in the Windows DPAPI secret store, name `cinder.pwvault.key.<profile>` |
| Synced copy | Supabase `records` table, kind `password`, one encrypted record per login |
| Clipboard copy | Windows clipboard, 30 seconds, marked "do not keep" |

Profiles (`--profile=work`) have separate vaults and keys.

## The local vault

* **Format.** `CPV1` magic, a random 12-byte nonce, AES-256-GCM over the JSON
  of every record (live logins, tombstones, the "never save here" list and the
  global on/off switch), with associated data `cinder|pwvault|v1|<profile>` so a
  file cannot be moved to another profile.
* **Key.** Random, created on first use, stored only in DPAPI (bound to the
  Windows account) and verified by reading it back. If the secret store cannot
  round-trip a key, the vault is **memory-only for that run** instead of
  writing anything under a key it might lose. It says so in the manager.
* **Writes.** Temp file + atomic rename, serialised, debounced. Large vaults
  are encrypted on a background isolate (above 48 KB) so typing never stalls.
* **Corruption.** A file that cannot be authenticated is *kept*, renamed
  `…unreadable-<time>` (three are retained), and a fresh vault starts. Wrong
  bytes never become "no passwords" silently, and are never deleted.
* **Limits.** 2000 logins, 500 never-save sites, user name 1 KB, password and
  note 4 KB each. Import is capped at 25 MB, 20 000 rows, 64 columns.

## Sync

Passwords are records of kind `password` in the same `CloudStore` that syncs
bookmarks and settings, so they use the account's vault key and AES-GCM with
record-bound associated data. What the server can see: that a record exists,
its size and update time. Not the site, user name or password.

* **Conflicts.** Last writer wins per login, by `updatedAt`. Clock skew is
  clamped (a record "from more than a day in the future" is treated as now).
* **Deletes** are tombstones (no secrets, newer timestamp) kept 180 days so a
  delete on one PC reaches the others, then dropped.
* **Duplicates.** Two PCs that saved the same site + user name before syncing
  are merged into the newest.
* **Sign-out.** Records that were synced are wiped from this PC; logins that
  have *not* uploaded yet are kept (and sign-out first waits up to 6 s to
  flush them). Starting offline never wipes anything.
* **Paging.** The server returns 1000 rows per request; Cinder pages until it
  has them all (server cap 2000 per kind).
* **Not synced:** private windows, the "never save" list is synced, the
  clipboard is not.

## How the page is involved

A small script is added to every top-level http(s) page. It only *reports*; the
decision, the UI and the secrets live in the browser process.

1. **Where it runs.** Top frame only, `http:` / `https:` only. Iframes are never
   filled and never reported (a cross-origin frame cannot be told apart from the
   page by the web-view plugin, so Cinder does not try).
2. **What it sends.** Only: *a login field got focus* (kind, rectangle), *a form
   was submitted* (user name and password as typed), *which password fields exist
   now*, and *arrow / Enter pressed while the drop-down is open*. Only events
   with `isTrusted` count: a page cannot fake a click or keystroke to make Cinder
   save or fill.
3. **Who is talking.** The plugin gives no frame or sender information, so every
   message carries (a) a **per-tab random token** that lives only inside the
   script's closure and in Cinder, (b) a per-document id, and (c) the page's
   origin. Cinder drops a message unless the token matches (constant-time
   compare), the claimed origin equals the origin of the tab's current address,
   and the document id is plausible. A page script cannot read the token
   (closure) or the hook name (non-enumerable property with a random name), and
   it cannot call `postMessage` for the script because the script captured the
   function before page code ran.
4. **Filling** is a one-off script Cinder sends, which re-checks
   `location.origin` against the origin the login was saved for, fills **only
   visible, enabled fields** (hidden "honeypot" inputs are skipped), uses the
   native value setter and fires `input` / `change` so frameworks notice.
   Cinder also re-checks the origin on its side immediately before building the
   script (`fillLogin`), whoever asked.
5. **Passwords never go into the DOM early.** Nothing is pre-filled on page
   load. A password is in the page only after you picked a line (or pressed
   Enter on it) and only in that origin's own form.
6. **The UI is not in the page.** The drop-down, the save bubble and the manager
   are Flutter widgets drawn above the web view, so a page cannot style, read,
   click or overlay them.

### Which logins match a site

Exact **scheme + host + port**, with these rules (`PasswordOrigin`):

* `www.example.com` and `example.com` are the same site; no other subdomain
  merging (`login.example.com` ≠ `example.com`).
* A login saved on **`https://` is never offered on `http://`**, even for the
  same host (a downgrade would hand it to the network). A login saved on
  `http://` may be offered on the `https://` version of the same site.
* Internationalised names compare in punycode.
* `*.cinder.local` (extension pages), `file:`, `chrome:`, `javascript:` and
  every non-http(s) scheme never match.

### When Cinder offers to save

A save is offered only after the sign-in **worked**, so wrong passwords are not
saved:

* the password field is gone — the next page has none, or the same page removed
  the form (single-page apps), and
* it is not the same form again with an error. A slow server is handled: the
  verdict waits for the new document or the final report of the old one.
* **User name first, password next** (Google-style) is joined for up to 3
  minutes, on the same site only.
* *Forgot password?*, *Continue with Google/Apple…* and *Show* buttons are not
  submits.
* A password Cinder generated is flagged so the offer says so.
* Sites you marked *Never*, and the global *Offer to save* switch, suppress it.
* Updating: if the user name is already saved with a different password, the
  offer is *Update*; same password, nothing is offered.

## The clipboard

Copy password (manager, generator) goes through `SecretClipboard`:

* The text is placed with `ExcludeClipboardContentFromMonitorProcessing`,
  `Clipboard Viewer Ignore`, `CanIncludeInClipboardHistory = 0` and
  `CanUploadToCloudClipboard = 0`, so clipboard managers, Win+V history and
  cloud clipboard skip it.
* **30 seconds later it is cleared — but only if the clipboard still holds our
  copy.** Cinder compares the clipboard *sequence number* (it never reads the
  password back), so something you copied in the meantime is not destroyed.
* Also cleared when Cinder closes.
* User names are not secrets and use the plain clipboard.

## Windows Hello

*Show password*, *Copy password* and *Export* ask Windows to confirm it is you
(`UserConsentVerifier`, the system's Hello / PIN prompt, parented to the
window). Cinder only receives a verdict, never a PIN or a face. Results:

| Windows says | Cinder does |
|---|---|
| verified | go ahead |
| not configured / no device / disabled by policy | go ahead (nothing to ask — same as Chrome and Edge) |
| cancelled, retries used up, device busy | refuse |
| an earlier prompt is still open | refuse, and say so (one prompt at a time) |
| the check could not run at all | refuse (fail closed) |

One prompt can be open at a time. Autofill from the drop-down is **not** gated:
the person at the keyboard is already in the page, as in other browsers.

## What is never logged

Passwords, user names, keys, tokens and message bodies are never written to a
log, a `debugPrint`, an exception message or a file other than the vault.
Where something fails, only the *type* of the error is printed
(`PasswordVault write failed: FileSystemException`). `SaveOffer` and
`VaultEntry` override `toString()` to leave the password out. This is enforced:
`test/passwords/no_secret_logging_test.dart` fails if a log call interpolates
anything but an error type.

## Import and export

* **Import** reads the CSV, shows what it found (*"Import 143 passwords?"* and
  how many rows were skipped: no password, not a web address, too long), and
  offers to *replace saved passwords that differ* and to *delete the file
  afterwards* (it is plain text). Entries merge by site + user name.
* Recognised columns (case-insensitive): `url`/`origin`/`login_uri`/`website`,
  `username`/`login`/`email`, `password`, `name`/`title`, `note(s)`; Chrome's
  `name,url,username,password,note`, Firefox's `url,username,password,…`, and
  Bitwarden's `login_uri,login_username,login_password`. Quotes, commas, newlines
  inside quotes and a byte-order mark are handled. Cinder never evaluates
  anything in the file.
* **Export** writes `Cinder Passwords.csv` in Chrome's format
  (`name,url,username,password,note`), after a warning and a Windows Hello check.
  Values are written exactly as stored (quoted where CSV needs it), so a password
  that starts with `=`, `+`, `-` or `@` survives a round trip; it also means a
  spreadsheet may treat such a cell as a formula, so open the file in a text
  editor or import it straight into the other browser, then delete it.

## Limits (deliberate)

* Top frame only: logins inside iframes (some payment and SSO widgets) are not
  filled.
* No fill on page load and no "auto sign-in": always a click.
* Exact-origin matching: a login for `example.com` is not offered on
  `accounts.example.com`. Use *Add* in the manager for the other site.
* No breach check (it would need to send something about passwords to a
  server), no passkeys, no TOTP codes, no shared vaults, no attachments.
* 2000 logins per vault.
* The strength bar is a quick offline estimate from length and character
  variety (it penalises repeats, keyboard runs and a short list of very common
  passwords). It is a guide, not a dictionary-attack model: a long phrase of
  ordinary words can look stronger than it is.
* A hostile sync server can delete or withhold records and can roll back to an
  older version of the vault, because it holds the ciphertext; it cannot read
  or forge them (see the threat model).

## Tests

* `test/passwords/` — origin matching, vault crypto/persistence/sync,
  generator, CSV, login-flow state machine, page bridge, controller, no-secret-
  logging. `flutter test`.
* `test/passwords/secret_clipboard_test.dart` — the real clipboard, markers and
  timed clearing. Off by default (it touches your clipboard); run with
  `$env:CINDER_CLIPBOARD_TEST = '1'`.
* End-to-end on a release build, against a local login site and over the
  DevTools port (never global keyboard or mouse input): save, fill, update,
  generated passwords, wrong-origin refusal, private window.
