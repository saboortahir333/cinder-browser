# Post-quantum TLS (ML-KEM) in Cinder

## The problem

Someone who records encrypted traffic today can try to decrypt it later with a
quantum computer ("harvest now, decrypt later"). The part at risk is the TLS
key exchange. Chrome, Edge and Firefox now offer a **hybrid** exchange,
**X25519MLKEM768** (X25519 plus ML-KEM-768, FIPS 203): an attacker has to break
both halves.

Cinder has two kinds of traffic:

| Traffic | Who does the TLS | Post-quantum? |
|---|---|---|
| Web pages | The WebView2 engine (Chromium). Cinder warns below major version 131 (`kMinPostQuantumTlsMajor`). | Yes, with a current engine. |
| Cinder's own requests | Used to be Dart's `dart:io`. **Measured: it offers only X25519 / P-256 / P-384, no ML-KEM.** | **No → fixed by this change** for the requests listed below. |

## What was added

* `rust/src/secure_http/client.rs` – an HTTPS client on rustls + aws-lc-rs that
  offers `X25519MLKEM768` first, then X25519 / P-256 / P-384 for servers that do
  not have it. Certificates are checked by the platform (Windows store and
  revocation), so a CA the user has installed in Windows is trusted here too.
* `rust/src/secure_http/http.rs` – a strict HTTP/1.1 response reader.
* `rust/src/secure_http/ffi.rs` – two C functions (`cinder_https_request`,
  `cinder_https_free`) in the same library flutter_rust_bridge already loads
  (`rust_lib_saboor_browser.dll`). No generated bridge code was changed.
* `lib/network/native_https.dart` – Dart side: types, the byte format, the
  transports, and `SecureNetwork` (which also remembers what each host
  negotiated).
* `lib/network/pq_http_client.dart` – an `http.Client` so Supabase can use it.

Now using it: **Supabase** (sign-in, sync, storage via `Supabase.initialize(httpClient:)`),
the **update check**, and the **filter-list downloads**.

## Rules the client enforces (tested in Rust)

* `https` only; no user name in the address; redirects are returned, never followed.
* The server's certificate must validate; an invalid one is never retried over a weaker client.
* The address actually connected to must be public: loopback, private,
  link-local, unique-local, multicast and documentation ranges are refused
  (protects against a name that resolves to the user's own network).
* The negotiated key exchange is known **before** a request byte is written.
  With `requirePostQuantum` set, a classical connection is dropped without
  sending anything.
* Header names / values are validated (no line breaks); `Host`, `Content-Length`,
  `Transfer-Encoding`, `Cookie` and friends cannot be set by a caller.
* Response head, header count, chunk sizes and body are capped; a body with two
  different lengths, or both a length and chunked encoding, is refused
  (request-smuggling shapes); `101` upgrades are refused; a stream that ends
  without a clean TLS close is a truncation error.
* Timeouts cover connect, handshake and the whole response.

## What the tests prove

`cargo test` in `rust/` starts a local TLS server with a throw-away CA and
checks that:

* the client's first offered group is `X25519MLKEM768`;
* against a server that supports it, the connection **negotiates
  `X25519MLKEM768`** (both sides agree) over TLS 1.3;
* against a server that accepts **only** ML-KEM it still connects – and a
  classical-only control client **cannot** (so the test cannot pass by accident);
* against a classical-only server it falls back to X25519 and says so;
* `requirePostQuantum` sends nothing to a classical server;
* an untrusted certificate is refused and nothing is sent;
* the request / response rules above.

## Fallback

If the native library cannot be loaded, `FallbackTransport` uses Dart's TLS so
the app keeps working, and the result is marked "system TLS (no post-quantum)".
It is used **only** for a missing library, never after a certificate error, a
blocked address or a refused-classical connection.

## Not covered yet

* Weather, favicons and search suggestions still use Dart's TLS (the search
  suggestion request carries what the user types, so it is the next one to move).
* Supabase realtime (WebSocket) – the app does not use it today; it would not
  go through this client.
* A server only gets ML-KEM if it supports it. `SecureNetwork.observations`
  records what each host negotiated; showing that to the user is a UI step.
* The Rust tests and the Windows build of the new crates have to run in CI
  (`.github/workflows/pq-lock.yml` on branch `pq-tls`, which also commits the
  updated `rust/Cargo.lock`; delete that workflow afterwards).
