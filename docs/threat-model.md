# Cinder threat model (STRIDE)

Scope: the Cinder desktop app (Flutter shell + WebView2 engine), its Rust
filtering crate, the Supabase cloud used for encrypted sync, and the
extension runtime. Out of scope: bugs inside Chromium/WebView2 itself (we rely
on the Evergreen runtime being kept up to date by Windows) and physical access
to an unlocked PC.

## Assets

| Asset | Where it lives | Why it matters |
|---|---|---|
| Browsing data (history, bookmarks, tabs, permissions, settings) | Memory; end-to-end encrypted records in Supabase when signed in | Privacy |
| Master/vault key | Derived from the user's password; DPAPI-protected on disk | Decrypts all synced data |
| Session cookies, site storage | WebView2 profile folder (`%LOCALAPPDATA%\Cinder`) | Account takeover on websites |
| Saved passwords | `%LOCALAPPDATA%\Cinderault\passwords-<profile>.cpv` (AES-256-GCM, key in DPAPI); end-to-end encrypted records in Supabase when signed in | Account takeover on every site the user has an account on. Design: [`passwords.md`](passwords.md) |
| Installed extensions | `%LOCALAPPDATA%\Cinder\extensions` | Code running on pages |
| The installer and updates | GitHub releases | Supply chain |

## Trust boundaries

1. **Web content → browser chrome.** Pages are hostile. They reach the chrome only
   through `chrome.webview.postMessage` (the context-menu message, validated by
   `lib/security/page_messages.dart`, and the login-form messages of the password
   manager, which only count with the tab's secret token, see
   `lib/passwords/page_bridge.dart`) and through navigation/download/permission
   requests that go through `UrlPolicy`, the permission store and the download
   service.
2. **Browser ↔ cloud.** Supabase is untrusted for confidentiality: records are
   encrypted client-side. Row-level security restricts rows per user.
3. **Extension pages ↔ chrome.** Extension popups run on their own virtual origin
   with an allow-listed bridge (`lib/extensions/popup_bridge.dart`).
4. **Local machine.** Other processes of the same user are *not* fully trusted;
   other users certainly are not.
5. **Network.** Everything is assumed observable and modifiable.

## STRIDE

### Spoofing
| Threat | Mitigation | Residual |
|---|---|---|
| Look-alike (IDN/homograph) domains in the address bar | `UrlPolicy` shows punycode for mixed-script/confusable labels and warns | Whole-script confusables are not all detected |
| Page spoofs a chrome message (e.g. fake context menu) | Chrome accepts one message type, only from http(s) tabs, with strict field validation (`PageMessages`) | A page can still draw a *fake* menu inside its own area, like any browser |
| Forged extension package | CRX3 signature + extension-id binding verified before install | Store endpoint is unofficial; best effort |
| Fake update | Update check only *notifies*; installer comes from GitHub over HTTPS | Installer is currently unsigned (SignPath declined), so SmartScreen warns |
| Plain-HTTP page impersonation | HTTPS-only mode upgrades http:// and asks before falling back | User can opt into HTTP per site |
| The lock icon claims a secure connection that is not (mixed content, a certificate error, an old TLS setting) | The lock and the site panel show the engine's own report, read over the tab's in-process connection: `Security.visibleSecurityStateChanged` (`lib/security/tab_security.dart`, `connection_security.dart`). A lock needs the engine to say "secure" with no caveats; mixed content, obsolete TLS or a weak signature show "not fully secure"; a certificate error shows "not secure" with the reason in words. With no report yet it says "Checking connection…", and once the page has loaded with none, "Connection not confirmed". It never falls back to guessing from the address. The report is tied to the page's origin and dropped when the tab changes origin | **Not yet verified in WebView2.** Behaviour was measured against real headless Chrome (the same engine family): the event, its payload and the disable-then-enable re-ask. Whether WebView2 forwards it is untested, and until it does the lock shows "not confirmed" on https pages. The native allow-list entries (`Security.enable`, `Security.disable`, the event) are uncompiled |
| A server's certificate text spoofs or confuses the panel (right-to-left marks, control characters, huge fields) | The certificate bytes are read by a bounds-checked DER reader (`lib/security/certificate_details.dart`); every string from the network loses control and direction-changing characters and is length-capped; counts are capped; malformed input gives "could not be read". Fuzzed in `test/certificate_details_test.dart` and `test/connection_security_test.dart` | Look-alike names that use ordinary letters (a homograph in a certificate name) are shown as the certificate gives them |
| A page pretends to be the password manager (fake "save" / "fill" messages) | Login messages need the tab's random token (held in the script's closure, never in the DOM), a document id, `isTrusted` input, and a claimed origin equal to the tab's address; the UI is drawn by Flutter above the web view, not in the page | Cinder's script is added before any page script runs, so the page cannot get ahead of it; but an installed extension whose content scripts run on that site (page world), or code with DevTools access, can read what is typed or filled there, as in any browser |
| A look-alike site gets a saved password | Exact scheme + host + port match; `www.` is the only equivalence; punycode compare; https logins never go to http; nothing fills until the user picks a line, and Cinder re-checks the origin before building the fill script | A user who picks the saved login on a look-alike *they saved themselves* |

### Tampering
| Threat | Mitigation | Residual |
|---|---|---|
| Network attacker alters pages | HTTPS-only; WebView2 enforces TLS and blocks active mixed content natively | Passive mixed content (images) is upgraded/allowed by the engine |
| Tampered sync records | AES-GCM authenticated encryption with record-bound associated data | Server can delete/withhold records |
| Tampered or swapped vault file | AES-256-GCM with associated data `cinder|pwvault|v1|<profile>`; an unauthenticated file is set aside (`.unreadable-<time>`, newest three kept), never read as "empty" and never deleted | A same-user process can delete the file (data loss, not disclosure); the vault re-syncs from the account if signed in |
| Server serves an *older* version of a password (rollback) | Records are authenticated, so it cannot forge one; last-writer-wins by timestamp with a +1 day clock-skew clamp | A hostile server can still replay an older genuine record |
| Page forges a fill into another site's form | The fill script re-checks `location.origin` against the saved origin, fills only visible enabled fields, and the controller re-checks before sending it | — |
| Tampered filter lists | Fetched over HTTPS only, size-capped, parsed by a memory-safe Rust crate, fuzzed | A compromised list publisher can over-block (not run code) |
| Zip-slip / archive bombs in extensions | Path, symlink, count and size limits | — |
| Local process edits the profile | OS file permissions; DPAPI for secrets | Same-user malware can read cookies (true of every browser) |

### Repudiation
Cinder keeps no server-side audit trail of browsing. Security-relevant client
events (install of an extension, permission grants) are visible to the user in
the UI. No telemetry is sent (`lib/services/telemetry_consent.dart`).

### Information disclosure
| Threat | Mitigation | Residual |
|---|---|---|
| Cloud operator reads data | Client-side E2E encryption, key never leaves the device unwrapped | Metadata (record counts, timing, sizes) is visible |
| Saved passwords read from disk | AES-256-GCM vault; the 256-bit file key exists only in Windows DPAPI (account-bound); if DPAPI cannot round-trip a key the vault stays in memory for that run | **Same-user malware can call DPAPI and decrypt it** (as with every browser that relies on DPAPI); a stolen disk or another Windows account cannot |
| Passwords left on the clipboard | Copy marks the text "do not keep" (no Win+V history, no cloud clipboard, skipped by clipboard managers), clears it after 30 s only if the clipboard sequence number is still ours, and clears on exit | Another program that reads the clipboard in those 30 s |
| Someone at an unlocked PC reads or exports passwords | Show / copy / export require Windows Hello (UserConsentVerifier: Cinder gets a verdict, never a PIN); a Hello check that cannot run refuses | Autofill is not gated (the person is already in the page); a PC with no Hello/PIN configured has nothing to ask |
| Secrets in logs, crash text or exceptions | Passwords, user names, keys and tokens are never logged; only error *types* are printed; `toString()` of offers/entries omits the password; `test/passwords/no_secret_logging_test.dart` fails the build otherwise | OS crash dumps of process memory |
| Exported file leaks passwords | Warning + Hello before writing; the import dialog offers to delete the file | A plain-text CSV is plain text once written |
| Trackers fingerprint/follow the user | Request blocking with EasyList/EasyPrivacy; private windows are memory-only | No fingerprint-resistance beyond what WebView2 provides |
| Sites silently use camera, mic, location | Per-origin prompts, secure-origin only, revocable, abuse limiter | — |
| Private-window data persists | Separate process, temp profile deleted on exit, no cloud writes | Swap/crash dumps are OS-level |
| **Local DevTools port** | **Closed by default.** The request shield, site-data clearing, the memory probe and the compatibility renderer use each web view's *in-process* DevTools connection (a plugin channel to that one webview: no port, no websocket, nothing another process can reach). The native side only forwards an allow-listed set of methods and events with size caps (`third_party/webview_flutter_windows/windows/util/cdp_policy.h`, checked against the Dart callers by tests). The engine's loopback port opens only when the user starts Cinder with `--cinder-devtools` (or `CINDER_DEVTOOLS=1`), to dock the stock DevTools panel: random ephemeral port on 127.0.0.1, same-origin websocket, a permanent on-screen notice while open, and a port typed on the command line is stripped by the runner (`windows/runner/main.cpp`, guarded by `test/runner_devtools_optin_test.dart`) | **When the user opts in, any local process on the machine can connect to it** (as with every Chromium `--remote-debugging-port`), and could read what Cinder has filled into a page (and, by pausing the page's script, its message token). By default there is no such port. **Not yet verified on a Windows build:** the native bridge is not compiled here, and `integration_test/no_loopback_listener_e2e_test.dart` (asserts no TCP listener in the browser process tree) has not been run |
| The site panel's cookie list exposes session tokens | `lib/security/cookie_summary.dart` reads only descriptive fields (name, domain, path, flags, expiry); a cookie's value is never read. The list comes over the tab's in-process connection (`Network.getCookies`, already allowed), lives in memory until the panel closes, and is never written to disk, preferences or the cloud. Checked by `test/cookie_summary_test.dart` (imports, no `value` access) | A person at an unlocked window can see which cookies a site has set (not their contents) |
| Filter-list download reveals "a Cinder user" to list hosts | Fetch is anonymous and weekly | IP address visible to list publishers |
| Site icons (favicons) leak browsing to an icon service | Icons come from the visited site itself (`lib/services/favicon_service.dart`): the page's declared `<link rel=icon>`, else `/favicon.ico`. No third-party icon service. No cookies, no referrer, 200 KB cap, image magic-number check, no SVG, never over HTTP for an HTTPS page, never a redirect HTTPS→HTTP, never an address on the local network for a public page, kept in memory only | The site (or the CDN it names) sees one extra anonymous GET per host per run |
| Start-page weather card tells a weather service where the user is | Only `api.open-meteo.com` and `geocoding-api.open-meteo.com` are ever contacted (`lib/services/weather_service.dart`), over HTTPS, with no cookies, no account, no history. A forecast request carries the chosen city's coordinates rounded to ~1 km; a city search carries the typed name. No redirects, 64 KB cap, replies range-checked, never shown in private windows, can be hidden from the card's menu (no requests while hidden). Chosen city/units are saved with the user's other synced preferences | Open-Meteo sees the user's IP address and the city they chose, once per 15 minutes while a start page is open. The default city (Islamabad) is not derived from the user's location |
| "Clear cookies and site data" over DevTools | Runs over the tab's own in-process connection (no network endpoint), http(s) origins only, asks first (`lib/security/site_data.dart`) | None beyond the opt-in debugging port above, which this does not use |

### Denial of service
| Threat | Mitigation |
|---|---|
| Permission-prompt spam | Three blocks silence an origin; gesture-less notification/location prompts auto-deny |
| Huge/hostile URLs, JSON, messages, lists | Length caps (URL 8 KB, messages 16 KB, lists 30 MB), fuzz tests, Rust matcher never panics on arbitrary input |
| Broken filter freezes browsing | Filtering failures fail open; first navigation waits at most 5 s for the filter |
| Window-opening abuse | No native pop-up windows are ever created. A request from a click opens as a tab after the page-supplied address passes `UrlPolicy` (`lib/browser/popup_policy.dart`); one raised by script without a click is blocked with a notice; floods are capped at 3 tabs per 3 s per page. |

### Elevation of privilege
| Threat | Mitigation | Residual |
|---|---|---|
| Page reaches native/Dart code | Only the whitelisted context message and the token-gated login messages (strict field validation, size caps, top frame only); no host objects exposed | WebView2 sandbox bugs |
| Extension gains more than granted | MV3 permission model, per-site access, no privileged bridge in content scripts, popup bridge allow-list | Content scripts run in the page world (no isolated worlds in the plugin) |
| `javascript:`/`file:`/custom-scheme navigation | Default-deny scheme allow-list in `UrlPolicy` | — |
| Malicious dependency | `cargo audit`, `cargo deny`, pinned lockfiles, weekly CI schedule; Dependabot recommended for pub | Transitive Dart packages are reviewed manually |
| Malicious page host-mapped extension origin | `.cinder.local` hosts are internal-only, never filtered or navigable from web pages | — |

## What Cinder deliberately does *not* claim

* No post-quantum or custom-TLS claims: TLS is entirely WebView2/Chromium. The
  site panel shows the TLS version, cipher and key-exchange group exactly as the
  engine reports them (for example "X25519"), and never states more than that.
* No custom certificate-error UI: WebView2 shows its own interstitial and Cinder
  does not offer a bypass of its own.
* The "deceptive site" list is a local host list from abuse.ch URLhaus, not
  Google Safe Browsing (which requires an API key and a Google-operated server
  lookup). It catches known malware-distribution hosts only.

## Checks that enforce this

* `flutter test`: policy, parser, store and fuzz-style tests (`test/fuzz_inputs_test.dart`), and for passwords origin matching, vault crypto/persistence/sync, the login-flow state machine, the page bridge, CSV import/export, the generator and the no-secret-logging scan (`test/passwords/`).
* `cargo test`, `cargo audit`, `cargo deny check` and short `cargo fuzz` runs on every push and weekly (`.github/workflows/ci.yml`).
