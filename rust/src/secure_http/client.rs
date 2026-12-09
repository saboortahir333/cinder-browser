//! Cinder's own HTTPS client.
//!
//! Why it exists: the browser engine does the TLS for web pages, but Cinder's
//! own requests (account sign-in and sync, update checks, filter lists) used
//! Dart's TLS, which offers only X25519 / P-256 / P-384. Those groups can be
//! broken later by a quantum computer, so a recording made today could reveal
//! what was sent (the account password at sign-in, tokens). This client offers
//! the hybrid **X25519MLKEM768** key exchange (X25519 plus ML-KEM-768, FIPS 203)
//! first, as Chrome, Edge and Firefox do, and falls back to the classical groups
//! only when the server has nothing better.
//!
//! What it enforces, whatever the caller asks:
//!  * `https` only; no user name in the address; no redirects followed;
//!  * the server's certificate is checked by the platform (Windows' own store
//!    and revocation), so a CA the user trusts in Windows is trusted here too;
//!  * the address the name resolves to must be a public one (no loopback,
//!    private, link-local ranges), checked on the address actually connected to;
//!  * the negotiated key exchange is known *before* anything is sent, so a
//!    caller can require post-quantum and nothing leaves over a classical link;
//!  * sizes, header text and time are capped.

use std::io::{self, Write};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, TcpStream, ToSocketAddrs};
use std::sync::Arc;
use std::time::{Duration, Instant};

use rustls::client::danger::ServerCertVerifier;
use rustls::crypto::aws_lc_rs::{self, kx_group};
use rustls::crypto::CryptoProvider;
use rustls::pki_types::ServerName;
use rustls::{ClientConfig, ClientConnection, SupportedProtocolVersion};

use super::http::{self, HttpFault};

pub const MAX_URL_BYTES: usize = 8 * 1024;
pub const MAX_REQUEST_BODY: usize = 16 * 1024 * 1024;
pub const MAX_RESPONSE_BODY: usize = 64 * 1024 * 1024;
const MAX_HEADER_COUNT: usize = 32;
const MAX_HEADER_VALUE: usize = 8 * 1024;
const MIN_TIMEOUT: Duration = Duration::from_secs(1);
const MAX_TIMEOUT: Duration = Duration::from_secs(120);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const IO_TIMEOUT: Duration = Duration::from_secs(15);

/// Why a request failed. The numbers are shared with the Dart side.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum ErrorCode {
    InvalidRequest = 1,
    Dns = 2,
    BlockedAddress = 3,
    Connect = 4,
    Timeout = 5,
    Tls = 6,
    CertificateInvalid = 7,
    PostQuantumRequired = 8,
    Protocol = 9,
    TooLarge = 10,
    Internal = 11,
}

#[derive(Debug, Clone)]
pub struct HttpsError {
    pub code: ErrorCode,
    /// A short description. Never contains request data.
    pub message: String,
}

impl HttpsError {
    fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        HttpsError { code, message: message.into() }
    }
}

impl From<HttpFault> for HttpsError {
    fn from(f: HttpFault) -> Self {
        match f {
            HttpFault::TooLarge => HttpsError::new(ErrorCode::TooLarge, "response too large"),
            HttpFault::Timeout => HttpsError::new(ErrorCode::Timeout, "timed out"),
            HttpFault::BadHead => HttpsError::new(ErrorCode::Protocol, "invalid response head"),
            HttpFault::BadFraming => HttpsError::new(ErrorCode::Protocol, "ambiguous response framing"),
            HttpFault::Truncated => HttpsError::new(ErrorCode::Protocol, "response cut short"),
            HttpFault::Upgrade => HttpsError::new(ErrorCode::Protocol, "unexpected protocol upgrade"),
            HttpFault::Io => HttpsError::new(ErrorCode::Protocol, "read failed"),
        }
    }
}

#[derive(Debug, Clone)]
pub struct Request {
    pub method: String,
    pub url: String,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
    pub timeout: Duration,
    pub max_response_bytes: usize,
    /// Refuse TLS 1.2 (post-quantum key exchange exists only in TLS 1.3).
    pub tls13_only: bool,
    /// Send nothing unless the key exchange is post-quantum hybrid.
    pub require_post_quantum: bool,
}

/// What the connection actually used, as the TLS library reports it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TlsInfo {
    pub version: String,
    /// For example "X25519MLKEM768" or "X25519".
    pub key_exchange: String,
    /// True when the key exchange includes ML-KEM.
    pub post_quantum: bool,
}

#[derive(Debug, Clone)]
pub struct Response {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
    pub tls: TlsInfo,
}

/// The key-exchange groups Cinder offers, best first: the hybrid
/// post-quantum group, then the classical groups for servers without it.
pub fn pq_provider() -> CryptoProvider {
    let mut provider = aws_lc_rs::default_provider();
    provider.kx_groups = vec![
        kx_group::X25519MLKEM768,
        kx_group::X25519,
        kx_group::SECP256R1,
        kx_group::SECP384R1,
    ];
    provider
}

pub struct Client {
    config_13: Arc<ClientConfig>,
    config_any: Arc<ClientConfig>,
    allow_private: bool,
}

fn build_config(
    provider: Arc<CryptoProvider>,
    versions: &[&'static SupportedProtocolVersion],
    verifier: Arc<dyn ServerCertVerifier>,
) -> Result<ClientConfig, HttpsError> {
    let mut config = ClientConfig::builder_with_provider(provider)
        .with_protocol_versions(versions)
        .map_err(|e| HttpsError::new(ErrorCode::Internal, format!("tls setup: {e}")))?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    Ok(config)
}

impl Client {
    /// The client Cinder uses: the platform's certificate checks, public
    /// addresses only.
    pub fn platform() -> Result<Client, HttpsError> {
        let provider = Arc::new(pq_provider());
        let verifier = rustls_platform_verifier::Verifier::new(provider.clone())
            .map_err(|e| HttpsError::new(ErrorCode::Internal, format!("platform verifier: {e}")))?;
        Client::with_verifier(provider, Arc::new(verifier), false)
    }

    /// A client with its own certificate checks (used by tests, with a test
    /// authority, and by `platform`).
    pub fn with_verifier(
        provider: Arc<CryptoProvider>,
        verifier: Arc<dyn ServerCertVerifier>,
        allow_private: bool,
    ) -> Result<Client, HttpsError> {
        let config_13 = build_config(provider.clone(), &[&rustls::version::TLS13], verifier.clone())?;
        let config_any = build_config(
            provider,
            &[&rustls::version::TLS13, &rustls::version::TLS12],
            verifier,
        )?;
        Ok(Client { config_13: Arc::new(config_13), config_any: Arc::new(config_any), allow_private })
    }

    pub fn execute(&self, req: &Request) -> Result<Response, HttpsError> {
        let started = Instant::now();
        let timeout = req.timeout.clamp(MIN_TIMEOUT, MAX_TIMEOUT);
        let deadline = started + timeout;
        let max_body = req.max_response_bytes.min(MAX_RESPONSE_BODY);

        let target = Target::parse(req)?;
        // Build the request first: a bad header or method is refused before
        // any connection is made.
        let bytes = target.request_bytes(req)?;
        let addrs = self.resolve(&target)?;
        let mut tcp = connect(&addrs, deadline)?;
        tcp.set_nodelay(true).ok();

        let config = if req.tls13_only { self.config_13.clone() } else { self.config_any.clone() };
        let server_name = ServerName::try_from(target.sni.clone())
            .map_err(|_| HttpsError::new(ErrorCode::InvalidRequest, "invalid host name"))?;
        let mut conn = ClientConnection::new(config, server_name)
            .map_err(|e| HttpsError::new(ErrorCode::Tls, format!("tls setup: {e}")))?;

        // Handshake first, so the negotiated key exchange is known before any
        // request data is written.
        while conn.is_handshaking() {
            if Instant::now() >= deadline {
                return Err(HttpsError::new(ErrorCode::Timeout, "timed out"));
            }
            set_io_timeouts(&tcp, deadline);
            conn.complete_io(&mut tcp).map_err(map_tls_io)?;
        }

        let tls = TlsInfo::from_connection(&conn);
        if req.require_post_quantum && !tls.post_quantum {
            // Drop the connection without sending a byte of the request.
            conn.send_close_notify();
            let _ = conn.write_tls(&mut tcp);
            return Err(HttpsError::new(
                ErrorCode::PostQuantumRequired,
                format!("the server negotiated {} (not post-quantum)", tls.key_exchange),
            ));
        }

        let is_head = req.method.eq_ignore_ascii_case("HEAD");
        set_io_timeouts(&tcp, deadline);
        let parsed = {
            let mut stream = rustls::Stream::new(&mut conn, &mut tcp);
            stream.write_all(&bytes).map_err(map_tls_io)?;
            stream.flush().map_err(map_tls_io)?;
            http::read_response(&mut stream, is_head, max_body, deadline)?
        };
        conn.send_close_notify();
        let _ = conn.write_tls(&mut tcp);

        Ok(Response { status: parsed.status, headers: parsed.headers, body: parsed.body, tls })
    }

    fn resolve(&self, target: &Target) -> Result<Vec<SocketAddr>, HttpsError> {
        let all: Vec<SocketAddr> = (target.resolve_host.as_str(), target.port)
            .to_socket_addrs()
            .map_err(|_| HttpsError::new(ErrorCode::Dns, "could not look up the host"))?
            .collect();
        if all.is_empty() {
            return Err(HttpsError::new(ErrorCode::Dns, "no address for the host"));
        }
        let usable: Vec<SocketAddr> = all
            .into_iter()
            .filter(|a| self.allow_private || is_public_ip(a.ip()))
            .collect();
        if usable.is_empty() {
            return Err(HttpsError::new(
                ErrorCode::BlockedAddress,
                "the host resolves only to a private or local address",
            ));
        }
        Ok(usable)
    }
}

impl TlsInfo {
    fn from_connection(conn: &ClientConnection) -> TlsInfo {
        let version = match conn.protocol_version() {
            Some(rustls::ProtocolVersion::TLSv1_3) => "TLS 1.3".to_string(),
            Some(rustls::ProtocolVersion::TLSv1_2) => "TLS 1.2".to_string(),
            Some(other) => format!("{other:?}"),
            None => "unknown".to_string(),
        };
        let key_exchange = conn
            .negotiated_key_exchange_group()
            .map(|g| format!("{:?}", g.name()))
            .unwrap_or_else(|| "unknown".to_string());
        let post_quantum = key_exchange.contains("MLKEM");
        TlsInfo { version, key_exchange, post_quantum }
    }
}

fn set_io_timeouts(tcp: &TcpStream, deadline: Instant) {
    let left = deadline.saturating_duration_since(Instant::now()).max(Duration::from_millis(50));
    let t = left.min(IO_TIMEOUT);
    let _ = tcp.set_read_timeout(Some(t));
    let _ = tcp.set_write_timeout(Some(t));
}

fn connect(addrs: &[SocketAddr], deadline: Instant) -> Result<TcpStream, HttpsError> {
    let mut last = HttpsError::new(ErrorCode::Connect, "could not connect");
    for addr in addrs {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(HttpsError::new(ErrorCode::Timeout, "timed out"));
        }
        match TcpStream::connect_timeout(addr, left.min(CONNECT_TIMEOUT)) {
            Ok(s) => return Ok(s),
            Err(e) if e.kind() == io::ErrorKind::TimedOut => {
                last = HttpsError::new(ErrorCode::Timeout, "connect timed out")
            }
            Err(_) => last = HttpsError::new(ErrorCode::Connect, "could not connect"),
        }
    }
    Err(last)
}

fn map_tls_io(e: io::Error) -> HttpsError {
    if matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) {
        return HttpsError::new(ErrorCode::Timeout, "timed out");
    }
    if let Some(inner) = e.get_ref().and_then(|i| i.downcast_ref::<rustls::Error>()) {
        return match inner {
            rustls::Error::InvalidCertificate(why) => {
                HttpsError::new(ErrorCode::CertificateInvalid, format!("certificate: {why:?}"))
            }
            other => HttpsError::new(ErrorCode::Tls, format!("tls: {other}")),
        };
    }
    HttpsError::new(ErrorCode::Tls, "connection failed")
}

/// A parsed, validated address.
struct Target {
    /// The name for TLS (SNI and certificate check).
    sni: String,
    /// The name or address to look up (no brackets).
    resolve_host: String,
    /// What goes in the Host header.
    host_header: String,
    port: u16,
    path_and_query: String,
}

impl Target {
    fn parse(req: &Request) -> Result<Target, HttpsError> {
        let bad = |m: &str| HttpsError::new(ErrorCode::InvalidRequest, m.to_string());
        if req.url.len() > MAX_URL_BYTES {
            return Err(bad("address too long"));
        }
        let url = url::Url::parse(&req.url).map_err(|_| bad("invalid address"))?;
        if url.scheme() != "https" {
            return Err(bad("only https addresses are allowed"));
        }
        if !url.username().is_empty() || url.password().is_some() {
            return Err(bad("a user name in the address is not allowed"));
        }
        let host = match url.host() {
            Some(url::Host::Domain(d)) => d.to_string(),
            Some(url::Host::Ipv4(ip)) => ip.to_string(),
            Some(url::Host::Ipv6(ip)) => ip.to_string(),
            None => return Err(bad("the address has no host")),
        };
        if host.is_empty() || host.len() > 253 {
            return Err(bad("invalid host"));
        }
        let port = url.port_or_known_default().ok_or_else(|| bad("invalid port"))?;
        let is_v6 = matches!(url.host(), Some(url::Host::Ipv6(_)));
        let host_for_header = if is_v6 { format!("[{host}]") } else { host.clone() };
        let host_header = if port == 443 { host_for_header } else { format!("{host_for_header}:{port}") };
        let mut path_and_query = url.path().to_string();
        if path_and_query.is_empty() {
            path_and_query.push('/');
        }
        if let Some(q) = url.query() {
            path_and_query.push('?');
            path_and_query.push_str(q);
        }
        Ok(Target { sni: host.clone(), resolve_host: host, host_header, port, path_and_query })
    }

    fn request_bytes(&self, req: &Request) -> Result<Vec<u8>, HttpsError> {
        let bad = |m: &str| HttpsError::new(ErrorCode::InvalidRequest, m.to_string());
        let method = req.method.to_ascii_uppercase();
        if !matches!(method.as_str(), "GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE") {
            return Err(bad("method not allowed"));
        }
        if req.body.len() > MAX_REQUEST_BODY {
            return Err(bad("request body too large"));
        }
        if req.headers.len() > MAX_HEADER_COUNT {
            return Err(bad("too many headers"));
        }
        let mut out = Vec::with_capacity(512 + req.body.len());
        out.extend_from_slice(format!("{method} {} HTTP/1.1\r\n", self.path_and_query).as_bytes());
        out.extend_from_slice(format!("Host: {}\r\n", self.host_header).as_bytes());
        let mut has_agent = false;
        for (name, value) in &req.headers {
            if !valid_header_name(name) {
                return Err(bad("invalid header name"));
            }
            if !valid_header_value(value) {
                return Err(bad("invalid header value"));
            }
            let lower = name.to_ascii_lowercase();
            if FORBIDDEN_HEADERS.contains(&lower.as_str()) {
                return Err(bad("header not allowed"));
            }
            if lower == "user-agent" {
                has_agent = true;
            }
            out.extend_from_slice(format!("{name}: {value}\r\n").as_bytes());
        }
        if !has_agent {
            out.extend_from_slice(b"User-Agent: Cinder\r\n");
        }
        out.extend_from_slice(b"Accept-Encoding: identity\r\nConnection: close\r\n");
        if !req.body.is_empty() || matches!(method.as_str(), "POST" | "PUT" | "PATCH") {
            out.extend_from_slice(format!("Content-Length: {}\r\n", req.body.len()).as_bytes());
        }
        out.extend_from_slice(b"\r\n");
        out.extend_from_slice(&req.body);
        Ok(out)
    }
}

/// Headers the client writes itself, or that Cinder never sends.
const FORBIDDEN_HEADERS: &[&str] = &[
    "host",
    "content-length",
    "connection",
    "transfer-encoding",
    "te",
    "upgrade",
    "cookie",
    "expect",
    "accept-encoding",
    "proxy-authorization",
    "proxy-connection",
    "keep-alive",
];

fn valid_header_name(n: &str) -> bool {
    !n.is_empty()
        && n.len() <= 64
        && n.bytes().all(|b| b.is_ascii_alphanumeric() || b"!#$%&'*+-.^_`|~".contains(&b))
}

fn valid_header_value(v: &str) -> bool {
    v.len() <= MAX_HEADER_VALUE && v.bytes().all(|b| (b >= 0x20 && b != 0x7f) || b == b'\t')
}

/// True for an address a public website could have: not loopback, private,
/// link-local, unique-local, multicast or unspecified.
pub fn is_public_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => is_public_v4(v4),
        IpAddr::V6(v6) => {
            if let Some(mapped) = v6.to_ipv4_mapped() {
                return is_public_v4(mapped);
            }
            is_public_v6(v6)
        }
    }
}

fn is_public_v4(ip: Ipv4Addr) -> bool {
    let o = ip.octets();
    !(ip.is_unspecified()
        || ip.is_loopback()
        || ip.is_private()
        || ip.is_link_local()
        || ip.is_broadcast()
        || ip.is_multicast()
        || o[0] == 0
        // 192.0.0.0/24, documentation ranges and reserved space.
        || (o[0] == 192 && o[1] == 0 && o[2] == 0)
        || (o[0] == 192 && o[1] == 0 && o[2] == 2)
        || (o[0] == 198 && o[1] == 51 && o[2] == 100)
        || (o[0] == 203 && o[1] == 0 && o[2] == 113)
        || o[0] >= 240)
}

fn is_public_v6(ip: Ipv6Addr) -> bool {
    let s = ip.segments();
    !(ip.is_unspecified()
        || ip.is_loopback()
        || ip.is_multicast()
        // fc00::/7 unique-local, fe80::/10 link-local, 2001:db8::/32 documentation.
        || (s[0] & 0xfe00) == 0xfc00
        || (s[0] & 0xffc0) == 0xfe80
        || (s[0] == 0x2001 && s[1] == 0x0db8))
}

#[cfg(test)]
mod tests {
    use super::*;
    use rustls::crypto::SupportedKxGroup;
    use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
    use rustls::{NamedGroup, RootCertStore, ServerConfig, ServerConnection};
    use std::io::Read;
    use std::net::TcpListener;
    use std::sync::mpsc;
    use std::thread;

    // ---- a throwaway certificate authority and server -------------------------

    struct TestPki {
        ca_der: CertificateDer<'static>,
        leaf_der: CertificateDer<'static>,
        leaf_key: Vec<u8>,
    }

    fn test_pki() -> TestPki {
        let ca_key = rcgen::KeyPair::generate().unwrap();
        let mut ca_params = rcgen::CertificateParams::new(Vec::<String>::new()).unwrap();
        ca_params.is_ca = rcgen::IsCa::Ca(rcgen::BasicConstraints::Unconstrained);
        let mut dn = rcgen::DistinguishedName::new();
        dn.push(rcgen::DnType::CommonName, "Cinder test CA");
        ca_params.distinguished_name = dn;
        let ca = ca_params.self_signed(&ca_key).unwrap();

        let leaf_key = rcgen::KeyPair::generate().unwrap();
        let leaf_params = rcgen::CertificateParams::new(vec!["localhost".to_string()]).unwrap();
        let leaf = leaf_params.signed_by(&leaf_key, &ca, &ca_key).unwrap();
        TestPki {
            ca_der: ca.der().clone(),
            leaf_der: leaf.der().clone(),
            leaf_key: leaf_key.serialize_der(),
        }
    }

    fn provider_with(groups: Vec<&'static dyn SupportedKxGroup>) -> Arc<CryptoProvider> {
        let mut p = aws_lc_rs::default_provider();
        p.kx_groups = groups;
        Arc::new(p)
    }

    fn client_trusting(pki: &TestPki, provider: Arc<CryptoProvider>, allow_private: bool) -> Client {
        let mut roots = RootCertStore::empty();
        roots.add(pki.ca_der.clone()).unwrap();
        let verifier = rustls::client::WebPkiServerVerifier::builder_with_provider(
            Arc::new(roots),
            provider.clone(),
        )
        .build()
        .unwrap();
        Client::with_verifier(provider, verifier, allow_private).unwrap()
    }

    /// What the server saw.
    #[derive(Debug)]
    struct Seen {
        #[allow(dead_code)]
        group: Option<String>,
        request: Vec<u8>,
    }

    /// Serves one connection with the given key-exchange groups and protocol
    /// versions, answers with `reply`, and reports what it saw.
    fn serve_once(
        pki: &TestPki,
        groups: Vec<&'static dyn SupportedKxGroup>,
        versions: &'static [&'static SupportedProtocolVersion],
        reply: Vec<u8>,
    ) -> (u16, mpsc::Receiver<Seen>) {
        let provider = provider_with(groups);
        let key = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(pki.leaf_key.clone()));
        let config = ServerConfig::builder_with_provider(provider)
            .with_protocol_versions(versions)
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![pki.leaf_der.clone(), pki.ca_der.clone()], key)
            .unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let (mut tcp, _) = listener.accept().unwrap();
            tcp.set_read_timeout(Some(Duration::from_secs(10))).ok();
            let mut conn = ServerConnection::new(Arc::new(config)).unwrap();
            let mut group = None;
            let mut request = Vec::new();
            let mut ok = true;
            while conn.is_handshaking() {
                if conn.complete_io(&mut tcp).is_err() {
                    ok = false;
                    break;
                }
            }
            if ok {
                group = conn.negotiated_key_exchange_group().map(|g| format!("{:?}", g.name()));
                let mut stream = rustls::Stream::new(&mut conn, &mut tcp);
                let mut buf = [0u8; 4096];
                // Read until the end of the request head (or the client leaves).
                loop {
                    match stream.read(&mut buf) {
                        Ok(0) | Err(_) => break,
                        Ok(n) => {
                            request.extend_from_slice(&buf[..n]);
                            if request.windows(4).any(|w| w == b"\r\n\r\n") {
                                break;
                            }
                        }
                    }
                }
                if !request.is_empty() {
                    let _ = stream.write_all(&reply);
                    let _ = stream.flush();
                }
                conn.send_close_notify();
                let _ = conn.write_tls(&mut tcp);
            }
            let _ = tx.send(Seen { group, request });
        });
        (port, rx)
    }

    fn get(port: u16) -> Request {
        Request {
            method: "GET".into(),
            url: format!("https://localhost:{port}/path?q=1"),
            headers: vec![("Accept".into(), "text/plain".into())],
            body: Vec::new(),
            timeout: Duration::from_secs(20),
            max_response_bytes: 1024 * 1024,
            tls13_only: false,
            require_post_quantum: false,
        }
    }

    const OK: &[u8] = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nhi";
    const TLS13: &[&SupportedProtocolVersion] = &[&rustls::version::TLS13];
    const TLS12: &[&SupportedProtocolVersion] = &[&rustls::version::TLS12];
    const BOTH: &[&SupportedProtocolVersion] = &[&rustls::version::TLS13, &rustls::version::TLS12];

    // ---- the point of all this: ML-KEM ---------------------------------------

    #[test]
    fn offers_ml_kem_first_and_keeps_the_classical_groups_as_fallback() {
        let p = pq_provider();
        let names: Vec<NamedGroup> = p.kx_groups.iter().map(|g| g.name()).collect();
        assert_eq!(names[0], NamedGroup::X25519MLKEM768, "the hybrid group must be preferred");
        assert!(names.contains(&NamedGroup::X25519));
        assert!(names.contains(&NamedGroup::secp256r1));
    }

    #[test]
    fn negotiates_x25519mlkem768_with_a_server_that_supports_it() {
        let pki = test_pki();
        let (port, seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768, kx_group::X25519], BOTH, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let resp = client.execute(&get(port)).expect("request");
        assert_eq!(resp.status, 200);
        assert_eq!(resp.body, b"hi");
        assert_eq!(resp.tls.key_exchange, "X25519MLKEM768");
        assert!(resp.tls.post_quantum);
        assert_eq!(resp.tls.version, "TLS 1.3");
        let s = seen.recv_timeout(Duration::from_secs(10)).unwrap();
        assert_eq!(s.group.as_deref(), Some("X25519MLKEM768"), "the server agrees");
        let head = String::from_utf8_lossy(&s.request).to_string();
        assert!(head.starts_with("GET /path?q=1 HTTP/1.1\r\n"), "{head}");
        assert!(head.contains(&format!("Host: localhost:{port}\r\n")));
        assert!(head.contains("Accept-Encoding: identity\r\n"));
    }

    #[test]
    fn works_with_a_server_that_speaks_only_ml_kem() {
        // Proves ML-KEM is really offered: this server accepts nothing else.
        let pki = test_pki();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let resp = client.execute(&get(port)).expect("request");
        assert_eq!(resp.tls.key_exchange, "X25519MLKEM768");
    }

    #[test]
    fn a_classical_only_client_cannot_reach_that_server() {
        // The control for the test above: without ML-KEM the handshake fails.
        let pki = test_pki();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, OK.to_vec());
        let classical = provider_with(vec![kx_group::X25519, kx_group::SECP256R1]);
        let client = client_trusting(&pki, classical, true);
        let err = client.execute(&get(port)).unwrap_err();
        assert_eq!(err.code, ErrorCode::Tls, "{err:?}");
    }

    #[test]
    fn falls_back_to_x25519_when_the_server_has_no_ml_kem() {
        let pki = test_pki();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519, kx_group::SECP256R1], BOTH, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let resp = client.execute(&get(port)).expect("request");
        assert_eq!(resp.status, 200);
        assert_eq!(resp.tls.key_exchange, "X25519");
        assert!(!resp.tls.post_quantum);
    }

    #[test]
    fn require_post_quantum_sends_nothing_over_a_classical_connection() {
        let pki = test_pki();
        let (port, seen) = serve_once(&pki, vec![kx_group::X25519], TLS13, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.require_post_quantum = true;
        req.headers.push(("Authorization".into(), "Bearer SECRET-TOKEN".into()));
        let err = client.execute(&req).unwrap_err();
        assert_eq!(err.code, ErrorCode::PostQuantumRequired, "{err:?}");
        assert!(err.message.contains("X25519"), "{}", err.message);
        let s = seen.recv_timeout(Duration::from_secs(10)).unwrap();
        assert!(s.request.is_empty(), "no request bytes may reach a classical server");
    }

    #[test]
    fn require_post_quantum_succeeds_when_the_server_has_it() {
        let pki = test_pki();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768, kx_group::X25519], BOTH, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.require_post_quantum = true;
        assert_eq!(client.execute(&req).unwrap().status, 200);
    }

    #[test]
    fn tls13_only_refuses_a_tls12_server() {
        let pki = test_pki();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519, kx_group::SECP256R1], TLS12, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.tls13_only = true;
        assert_eq!(client.execute(&req).unwrap_err().code, ErrorCode::Tls);
        // Without the flag the same kind of server is reachable (classical, TLS 1.2).
        let (port2, _s2) = serve_once(&pki, vec![kx_group::X25519, kx_group::SECP256R1], TLS12, OK.to_vec());
        let resp = client.execute(&get(port2)).unwrap();
        assert_eq!(resp.tls.version, "TLS 1.2");
        assert!(!resp.tls.post_quantum);
    }

    // ---- certificate and address checks ---------------------------------------

    #[test]
    fn an_untrusted_certificate_is_refused_and_nothing_is_sent() {
        let pki = test_pki();
        let other = test_pki(); // a different authority: the client does not trust it
        let (port, seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, OK.to_vec());
        let client = client_trusting(&other, Arc::new(pq_provider()), true);
        let err = client.execute(&get(port)).unwrap_err();
        assert_eq!(err.code, ErrorCode::CertificateInvalid, "{err:?}");
        let s = seen.recv_timeout(Duration::from_secs(10)).unwrap();
        assert!(s.request.is_empty());
    }

    #[test]
    fn loopback_and_private_addresses_are_blocked_by_default() {
        let pki = test_pki();
        let client = client_trusting(&pki, Arc::new(pq_provider()), false);
        let err = client.execute(&get(9)).unwrap_err();
        assert_eq!(err.code, ErrorCode::BlockedAddress, "{err:?}");
        let mut by_ip = get(9);
        by_ip.url = "https://127.0.0.1:9/".into();
        assert_eq!(client.execute(&by_ip).unwrap_err().code, ErrorCode::BlockedAddress);
    }

    #[test]
    fn public_address_rules() {
        let yes = ["8.8.8.8", "1.1.1.1", "140.82.112.3", "2606:4700:4700::1111", "198.18.0.1"];
        let no = [
            "127.0.0.1", "10.0.0.1", "172.16.5.4", "192.168.1.1", "169.254.1.1", "0.0.0.0",
            "224.0.0.1", "255.255.255.255", "::1", "::", "fe80::1", "fc00::1", "fd12:3456::1",
            "ff02::1", "::ffff:127.0.0.1", "::ffff:10.1.2.3", "2001:db8::1", "192.0.2.5",
            "203.0.113.9", "240.0.0.1",
        ];
        for s in yes {
            assert!(is_public_ip(s.parse().unwrap()), "{s} should be public");
        }
        for s in no {
            assert!(!is_public_ip(s.parse().unwrap()), "{s} should be blocked");
        }
    }

    // ---- request validation ---------------------------------------------------

    fn parse_err(mutate: impl FnOnce(&mut Request)) -> HttpsError {
        let pki = test_pki();
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(1);
        mutate(&mut req);
        client.execute(&req).unwrap_err()
    }

    #[test]
    fn bad_requests_are_refused_before_any_connection() {
        let cases: Vec<Box<dyn FnOnce(&mut Request)>> = vec![
            Box::new(|r| r.url = "http://example.com/".into()),
            Box::new(|r| r.url = "ftp://example.com/".into()),
            Box::new(|r| r.url = "https://user:pw@example.com/".into()),
            Box::new(|r| r.url = "https://user@example.com/".into()),
            Box::new(|r| r.url = "https://".into()),
            Box::new(|r| r.url = format!("https://example.com/{}", "a".repeat(MAX_URL_BYTES))),
            Box::new(|r| r.method = "CONNECT".into()),
            Box::new(|r| r.method = "GET / HTTP/1.1\r\nX: ".into()),
            Box::new(|r| r.headers = vec![("X-A".into(), "v\r\nInjected: 1".into())]),
            Box::new(|r| r.headers = vec![("X A".into(), "v".into())]),
            Box::new(|r| r.headers = vec![("Host".into(), "evil.test".into())]),
            Box::new(|r| r.headers = vec![("content-length".into(), "5".into())]),
            Box::new(|r| r.headers = vec![("Transfer-Encoding".into(), "chunked".into())]),
            Box::new(|r| r.headers = vec![("Cookie".into(), "a=b".into())]),
            Box::new(|r| r.headers = (0..40).map(|i| (format!("X-{i}"), "v".to_string())).collect()),
            Box::new(|r| r.body = vec![0; MAX_REQUEST_BODY + 1]),
        ];
        for (i, case) in cases.into_iter().enumerate() {
            let err = parse_err(case);
            assert_eq!(err.code, ErrorCode::InvalidRequest, "case {i}: {err:?}");
        }
    }

    // ---- responses over a real TLS connection ---------------------------------

    #[test]
    fn a_post_sends_its_body_and_length() {
        let pki = test_pki();
        let (port, seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, OK.to_vec());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.method = "post".into();
        req.body = b"{\"a\":1}".to_vec();
        req.headers.push(("Content-Type".into(), "application/json".into()));
        assert_eq!(client.execute(&req).unwrap().status, 200);
        let s = seen.recv_timeout(Duration::from_secs(10)).unwrap();
        let head = String::from_utf8_lossy(&s.request).to_string();
        assert!(head.starts_with("POST /path?q=1 HTTP/1.1\r\n"), "{head}");
        assert!(head.contains("Content-Length: 7\r\n"));
        assert!(head.contains("Content-Type: application/json\r\n"));
    }

    #[test]
    fn a_redirect_is_returned_not_followed() {
        let pki = test_pki();
        let reply = b"HTTP/1.1 302 Found\r\nLocation: http://evil.test/\r\nContent-Length: 0\r\n\r\n".to_vec();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, reply);
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let resp = client.execute(&get(port)).unwrap();
        assert_eq!(resp.status, 302);
        assert!(resp.headers.iter().any(|(n, v)| n == "Location" && v == "http://evil.test/"));
    }

    #[test]
    fn an_oversized_response_is_refused() {
        let pki = test_pki();
        let reply = b"HTTP/1.1 200 OK\r\nContent-Length: 5000\r\n\r\n".to_vec();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, reply);
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.max_response_bytes = 1000;
        assert_eq!(client.execute(&req).unwrap_err().code, ErrorCode::TooLarge);
    }

    #[test]
    fn a_chunked_response_is_decoded() {
        let pki = test_pki();
        let reply = b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n".to_vec();
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, reply);
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        assert_eq!(client.execute(&get(port)).unwrap().body, b"abcde");
    }

    #[test]
    fn a_server_that_never_answers_times_out() {
        let pki = test_pki();
        // Accepts the handshake and the request, but replies with nothing.
        let (port, _seen) = serve_once(&pki, vec![kx_group::X25519MLKEM768], TLS13, Vec::new());
        let client = client_trusting(&pki, Arc::new(pq_provider()), true);
        let mut req = get(port);
        req.timeout = Duration::from_secs(2);
        let started = Instant::now();
        let err = client.execute(&req).unwrap_err();
        assert!(matches!(err.code, ErrorCode::Timeout | ErrorCode::Protocol), "{err:?}");
        assert!(started.elapsed() < Duration::from_secs(20));
    }
}
