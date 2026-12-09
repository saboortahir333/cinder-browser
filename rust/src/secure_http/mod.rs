//! Cinder's own network client with post-quantum key exchange (ML-KEM).
//!
//! * `http`   – a strict HTTP/1.1 response reader.
//! * `client` – the TLS client (X25519MLKEM768 first) and its safety rules.
//! * `ffi`    – the small C interface the Dart side calls.

pub mod client;
pub mod ffi;
pub mod http;
