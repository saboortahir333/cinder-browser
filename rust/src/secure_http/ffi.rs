//! The C interface the Dart side calls (through `dart:ffi`).
//!
//! One blocking call, `cinder_https_request`, and one release call,
//! `cinder_https_free`. The call blocks, so Dart runs it in a background
//! isolate. Nothing here can panic across the boundary and nothing here logs
//! request data.
//!
//! Request  = a JSON head plus a separate body buffer:
//!   head: {"method","url","headers":[["n","v"],...],"timeoutMs","maxResponseBytes",
//!          "tls13Only","requirePostQuantum"}
//! Response = one buffer: 4 bytes (big-endian) length N of a JSON meta,
//!   then N bytes of meta, then the response body.
//!   meta on success: {"ok":true,"status":200,"headers":[["n","v"],...],
//!                     "tls":{"version","keyExchange","postQuantum"}}
//!   meta on failure: {"ok":false,"code":<ErrorCode>,"message":"..."}

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::OnceLock;
use std::time::Duration;

use serde::Deserialize;
use serde_json::json;

use super::client::{Client, ErrorCode, HttpsError, Request, Response};

/// The request head is small; refuse anything absurd.
const MAX_HEAD_BYTES: usize = 64 * 1024;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct WireRequest {
    method: String,
    url: String,
    #[serde(default)]
    headers: Vec<(String, String)>,
    #[serde(default = "default_timeout_ms")]
    timeout_ms: u64,
    #[serde(default = "default_max_response")]
    max_response_bytes: usize,
    #[serde(default = "yes")]
    tls13_only: bool,
    #[serde(default)]
    require_post_quantum: bool,
}

fn default_timeout_ms() -> u64 {
    30_000
}
fn default_max_response() -> usize {
    8 * 1024 * 1024
}
fn yes() -> bool {
    true
}

fn shared_client() -> Result<&'static Client, HttpsError> {
    static CLIENT: OnceLock<Result<Client, HttpsError>> = OnceLock::new();
    CLIENT.get_or_init(Client::platform).as_ref().map_err(|e| e.clone())
}

fn envelope(meta: serde_json::Value, body: &[u8]) -> Vec<u8> {
    let meta = serde_json::to_vec(&meta).unwrap_or_else(|_| b"{\"ok\":false,\"code\":11}".to_vec());
    let mut out = Vec::with_capacity(4 + meta.len() + body.len());
    out.extend_from_slice(&(meta.len() as u32).to_be_bytes());
    out.extend_from_slice(&meta);
    out.extend_from_slice(body);
    out
}

fn failure(code: ErrorCode, message: &str) -> Vec<u8> {
    envelope(json!({ "ok": false, "code": code as i32, "message": message }), &[])
}

fn success(resp: Response) -> Vec<u8> {
    let headers: Vec<[String; 2]> = resp.headers.into_iter().map(|(n, v)| [n, v]).collect();
    envelope(
        json!({
            "ok": true,
            "status": resp.status,
            "headers": headers,
            "tls": {
                "version": resp.tls.version,
                "keyExchange": resp.tls.key_exchange,
                "postQuantum": resp.tls.post_quantum,
            },
        }),
        &resp.body,
    )
}

/// The whole request, as safe Rust (also what the tests call).
pub fn handle(head: &[u8], body: &[u8]) -> Vec<u8> {
    if head.len() > MAX_HEAD_BYTES {
        return failure(ErrorCode::InvalidRequest, "request head too large");
    }
    let wire: WireRequest = match serde_json::from_slice(head) {
        Ok(w) => w,
        Err(_) => return failure(ErrorCode::InvalidRequest, "malformed request"),
    };
    let client = match shared_client() {
        Ok(c) => c,
        Err(e) => return failure(e.code, &e.message),
    };
    let req = Request {
        method: wire.method,
        url: wire.url,
        headers: wire.headers,
        body: body.to_vec(),
        timeout: Duration::from_millis(wire.timeout_ms),
        max_response_bytes: wire.max_response_bytes,
        tls13_only: wire.tls13_only,
        require_post_quantum: wire.require_post_quantum,
    };
    match client.execute(&req) {
        Ok(resp) => success(resp),
        Err(e) => failure(e.code, &e.message),
    }
}

/// Runs one HTTPS request. Returns a buffer to release with
/// `cinder_https_free(ptr, *out_len)`, or null if `out_len` was null.
///
/// # Safety
/// `head` must point to `head_len` readable bytes and `body` to `body_len`
/// readable bytes (`body` may be null when `body_len` is 0). `out_len` must be
/// a valid pointer to one `usize`.
#[no_mangle]
pub unsafe extern "C" fn cinder_https_request(
    head: *const u8,
    head_len: usize,
    body: *const u8,
    body_len: usize,
    out_len: *mut usize,
) -> *mut u8 {
    if out_len.is_null() {
        return std::ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        if head.is_null() || head_len == 0 {
            return failure(ErrorCode::InvalidRequest, "empty request");
        }
        if body_len > 0 && body.is_null() {
            return failure(ErrorCode::InvalidRequest, "missing body");
        }
        let head = std::slice::from_raw_parts(head, head_len);
        let body: &[u8] = if body_len == 0 { &[] } else { std::slice::from_raw_parts(body, body_len) };
        handle(head, body)
    }));
    let buf = result.unwrap_or_else(|_| failure(ErrorCode::Internal, "internal error"));
    let boxed = buf.into_boxed_slice();
    *out_len = boxed.len();
    Box::into_raw(boxed) as *mut u8
}

/// Releases a buffer returned by `cinder_https_request`.
///
/// # Safety
/// `ptr` and `len` must be exactly a pointer and length returned by one call
/// to `cinder_https_request`, and must not be used again.
#[no_mangle]
pub unsafe extern "C" fn cinder_https_free(ptr: *mut u8, len: usize) {
    if ptr.is_null() {
        return;
    }
    drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(ptr, len)));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn split(buf: &[u8]) -> (serde_json::Value, &[u8]) {
        let n = u32::from_be_bytes(buf[..4].try_into().unwrap()) as usize;
        (serde_json::from_slice(&buf[4..4 + n]).unwrap(), &buf[4 + n..])
    }

    fn code(buf: &[u8]) -> i64 {
        let (meta, body) = split(buf);
        assert_eq!(meta["ok"], false);
        assert!(body.is_empty());
        meta["code"].as_i64().unwrap()
    }

    #[test]
    fn malformed_requests_fail_cleanly() {
        let invalid = ErrorCode::InvalidRequest as i64;
        assert_eq!(code(&handle(b"not json", b"")), invalid);
        assert_eq!(code(&handle(b"{}", b"")), invalid);
        // Unknown fields are refused, not ignored.
        let extra = br#"{"method":"GET","url":"https://example.com/","verifyCertificates":false}"#;
        assert_eq!(code(&handle(extra, b"")), invalid);
        // A plain-http address never leaves the process.
        let http = br#"{"method":"GET","url":"http://example.com/"}"#;
        assert_eq!(code(&handle(http, b"")), invalid);
        let big = vec![b' '; MAX_HEAD_BYTES + 1];
        assert_eq!(code(&handle(&big, b"")), invalid);
    }

    #[test]
    fn a_private_address_is_refused_through_the_interface_too() {
        let head = br#"{"method":"GET","url":"https://127.0.0.1:9/"}"#;
        assert_eq!(code(&handle(head, b"")), ErrorCode::BlockedAddress as i64);
    }

    #[test]
    fn the_c_interface_round_trips_and_frees() {
        let head = br#"{"method":"GET","url":"http://example.com/"}"#;
        let mut len = 0usize;
        unsafe {
            let ptr = cinder_https_request(head.as_ptr(), head.len(), std::ptr::null(), 0, &mut len);
            assert!(!ptr.is_null());
            let buf = std::slice::from_raw_parts(ptr, len).to_vec();
            assert_eq!(code(&buf), ErrorCode::InvalidRequest as i64);
            cinder_https_free(ptr, len);
            // Null arguments are tolerated.
            assert!(cinder_https_request(std::ptr::null(), 0, std::ptr::null(), 0, std::ptr::null_mut()).is_null());
            let ptr = cinder_https_request(std::ptr::null(), 0, std::ptr::null(), 0, &mut len);
            let buf = std::slice::from_raw_parts(ptr, len).to_vec();
            assert_eq!(code(&buf), ErrorCode::InvalidRequest as i64);
            cinder_https_free(ptr, len);
            cinder_https_free(std::ptr::null_mut(), 0);
        }
    }

    #[test]
    fn the_envelope_layout_is_length_meta_body() {
        let buf = envelope(json!({"ok": true}), b"BODY");
        let (meta, body) = split(&buf);
        assert_eq!(meta["ok"], true);
        assert_eq!(body, b"BODY");
    }
}
