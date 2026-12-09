//! A small, strict HTTP/1.1 response reader.
//!
//! It reads what a server sends back over an already-established TLS stream.
//! Everything here treats the bytes as hostile: the header block, the number of
//! headers, every length and the body are capped; framing that could be read two
//! ways (a body length given twice with different values, or both a length and
//! chunked encoding) is refused rather than guessed at; and 1xx "upgrade"
//! responses are not accepted. Redirects are returned as they are, never followed.

use std::io::{ErrorKind, Read};
use std::time::Instant;

/// Largest response head (status line + headers) accepted.
pub const MAX_HEAD_BYTES: usize = 32 * 1024;
const MAX_HEADERS: usize = 64;
const MAX_CHUNK_LINE: usize = 1024;
const MAX_TRAILER_BYTES: usize = 8 * 1024;
const MAX_INTERIM_RESPONSES: usize = 8;

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum HttpFault {
    /// The head is too large, has too many headers or is not valid HTTP.
    BadHead,
    /// Unclear or conflicting body framing.
    BadFraming,
    /// The body is larger than the caller allows.
    TooLarge,
    /// The connection ended before the message did.
    Truncated,
    /// The overall time limit passed.
    Timeout,
    /// A 101 / upgrade response, which Cinder never asks for.
    Upgrade,
    /// Reading failed for another reason.
    Io,
}

#[derive(Debug, PartialEq, Eq)]
pub struct ParsedResponse {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

struct Reader<'a, R: Read> {
    inner: &'a mut R,
    buf: Vec<u8>,
    pos: usize,
    deadline: Instant,
    /// True once the peer has closed the stream cleanly.
    eof: bool,
}

impl<'a, R: Read> Reader<'a, R> {
    fn new(inner: &'a mut R, deadline: Instant) -> Self {
        Reader { inner, buf: Vec::new(), pos: 0, deadline, eof: false }
    }

    fn unread(&self) -> &[u8] {
        &self.buf[self.pos..]
    }

    /// Reads more bytes from the stream. Returns the number added (0 = clean end).
    fn fill(&mut self) -> Result<usize, HttpFault> {
        if self.eof {
            return Ok(0);
        }
        if Instant::now() >= self.deadline {
            return Err(HttpFault::Timeout);
        }
        // Drop what was consumed so the buffer does not grow without bound.
        if self.pos > 0 && self.pos == self.buf.len() {
            self.buf.clear();
            self.pos = 0;
        }
        let mut chunk = [0u8; 8192];
        loop {
            match self.inner.read(&mut chunk) {
                Ok(0) => {
                    self.eof = true;
                    return Ok(0);
                }
                Ok(n) => {
                    self.buf.extend_from_slice(&chunk[..n]);
                    return Ok(n);
                }
                Err(e) if e.kind() == ErrorKind::Interrupted => continue,
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                    return Err(HttpFault::Timeout)
                }
                // A TLS stream that ends without the peer's close notice is a
                // possible truncation attack, not a clean end.
                Err(e) if e.kind() == ErrorKind::UnexpectedEof => return Err(HttpFault::Truncated),
                Err(_) => return Err(HttpFault::Io),
            }
        }
    }

    /// Takes exactly `n` bytes (reading more if needed).
    fn take(&mut self, n: usize) -> Result<Vec<u8>, HttpFault> {
        while self.unread().len() < n {
            if self.fill()? == 0 {
                return Err(HttpFault::Truncated);
            }
        }
        let out = self.buf[self.pos..self.pos + n].to_vec();
        self.pos += n;
        Ok(out)
    }

    /// Reads one line ending in CRLF (or bare LF), without the line ending,
    /// of at most `max` bytes.
    fn line(&mut self, max: usize) -> Result<Vec<u8>, HttpFault> {
        loop {
            if let Some(i) = self.unread().iter().position(|&b| b == b'\n') {
                if i > max {
                    return Err(HttpFault::BadFraming);
                }
                let mut line = self.buf[self.pos..self.pos + i].to_vec();
                self.pos += i + 1;
                if line.last() == Some(&b'\r') {
                    line.pop();
                }
                return Ok(line);
            }
            if self.unread().len() > max {
                return Err(HttpFault::BadFraming);
            }
            if self.fill()? == 0 {
                return Err(HttpFault::Truncated);
            }
        }
    }

    /// Everything up to the clean end of the stream, at most `max` bytes.
    fn rest(&mut self, max: usize) -> Result<Vec<u8>, HttpFault> {
        loop {
            if self.unread().len() > max {
                return Err(HttpFault::TooLarge);
            }
            if self.fill()? == 0 {
                break;
            }
        }
        let out = self.buf[self.pos..].to_vec();
        self.pos = self.buf.len();
        Ok(out)
    }
}

/// Reads one response. `head_request` is true for HEAD (no body follows).
/// `max_body` caps the body. `deadline` bounds the whole read.
pub fn read_response<R: Read>(
    stream: &mut R,
    head_request: bool,
    max_body: usize,
    deadline: Instant,
) -> Result<ParsedResponse, HttpFault> {
    let mut r = Reader::new(stream, deadline);

    let (status, headers) = read_head(&mut r)?;

    let no_body = head_request || status == 204 || status == 304 || (100..200).contains(&status);
    let body = if no_body { Vec::new() } else { read_body(&mut r, &headers, max_body)? };
    Ok(ParsedResponse { status, headers, body })
}

fn read_head<R: Read>(r: &mut Reader<'_, R>) -> Result<(u16, Vec<(String, String)>), HttpFault> {
    let mut interim = 0;
    loop {
        // Find the end of the head.
        let head_end = loop {
            if let Some(i) = find_head_end(r.unread()) {
                break i;
            }
            if r.unread().len() > MAX_HEAD_BYTES {
                return Err(HttpFault::BadHead);
            }
            if r.fill()? == 0 {
                return Err(HttpFault::Truncated);
            }
        };
        if head_end > MAX_HEAD_BYTES {
            return Err(HttpFault::BadHead);
        }

        let mut storage = [httparse::EMPTY_HEADER; MAX_HEADERS];
        let mut resp = httparse::Response::new(&mut storage);
        let parsed = resp.parse(&r.unread()[..head_end]);
        match parsed {
            Ok(httparse::Status::Complete(_)) => {}
            _ => return Err(HttpFault::BadHead),
        }
        let status = resp.code.ok_or(HttpFault::BadHead)?;
        if resp.version != Some(1) && resp.version != Some(0) {
            return Err(HttpFault::BadHead);
        }
        let mut headers = Vec::with_capacity(resp.headers.len());
        for h in resp.headers.iter() {
            let value = String::from_utf8_lossy(h.value).trim().to_string();
            headers.push((h.name.to_string(), value));
        }
        r.pos += head_end;

        if status == 101 {
            return Err(HttpFault::Upgrade);
        }
        // 100 Continue and other interim answers are skipped, a few at most.
        if (100..200).contains(&status) {
            interim += 1;
            if interim > MAX_INTERIM_RESPONSES {
                return Err(HttpFault::BadHead);
            }
            continue;
        }
        if !(200..600).contains(&status) {
            return Err(HttpFault::BadHead);
        }
        return Ok((status, headers));
    }
}

/// Index just past the blank line that ends a head, if it is there.
fn find_head_end(buf: &[u8]) -> Option<usize> {
    let mut i = 0;
    while i + 1 < buf.len() {
        if buf[i] == b'\n' {
            if buf[i + 1] == b'\n' {
                return Some(i + 2);
            }
            if i + 2 < buf.len() && buf[i + 1] == b'\r' && buf[i + 2] == b'\n' {
                return Some(i + 3);
            }
        }
        i += 1;
    }
    None
}

fn header_values<'h>(headers: &'h [(String, String)], name: &str) -> Vec<&'h str> {
    headers
        .iter()
        .filter(|(n, _)| n.eq_ignore_ascii_case(name))
        .map(|(_, v)| v.as_str())
        .collect()
}

fn read_body<R: Read>(
    r: &mut Reader<'_, R>,
    headers: &[(String, String)],
    max_body: usize,
) -> Result<Vec<u8>, HttpFault> {
    let te = header_values(headers, "transfer-encoding");
    let cl = header_values(headers, "content-length");

    if !te.is_empty() {
        // A message with both a length and an encoding can be read two ways,
        // which is how request-smuggling starts. Refuse it.
        if !cl.is_empty() {
            return Err(HttpFault::BadFraming);
        }
        let codings: Vec<String> = te
            .iter()
            .flat_map(|v| v.split(','))
            .map(|s| s.trim().to_ascii_lowercase())
            .filter(|s| !s.is_empty())
            .collect();
        if codings.last().map(String::as_str) != Some("chunked") || codings.len() != 1 {
            return Err(HttpFault::BadFraming);
        }
        return read_chunked(r, max_body);
    }

    if !cl.is_empty() {
        let mut length: Option<usize> = None;
        for v in &cl {
            // A list ("5, 5") is allowed only if every item is the same number.
            for part in v.split(',') {
                let p = part.trim();
                if p.is_empty() || !p.bytes().all(|b| b.is_ascii_digit()) || p.len() > 12 {
                    return Err(HttpFault::BadFraming);
                }
                let n: usize = p.parse().map_err(|_| HttpFault::BadFraming)?;
                match length {
                    None => length = Some(n),
                    Some(prev) if prev == n => {}
                    Some(_) => return Err(HttpFault::BadFraming),
                }
            }
        }
        let n = length.ok_or(HttpFault::BadFraming)?;
        if n > max_body {
            return Err(HttpFault::TooLarge);
        }
        return r.take(n);
    }

    // No length: the body runs to the end of the connection.
    r.rest(max_body)
}

fn read_chunked<R: Read>(r: &mut Reader<'_, R>, max_body: usize) -> Result<Vec<u8>, HttpFault> {
    let mut body = Vec::new();
    loop {
        let line = r.line(MAX_CHUNK_LINE)?;
        let text = std::str::from_utf8(&line).map_err(|_| HttpFault::BadFraming)?;
        // "1a;name=value": the size, then optional extensions we ignore.
        let size_text = text.split(';').next().unwrap_or("").trim();
        if size_text.is_empty()
            || size_text.len() > 8
            || !size_text.bytes().all(|b| b.is_ascii_hexdigit())
        {
            return Err(HttpFault::BadFraming);
        }
        let size = usize::from_str_radix(size_text, 16).map_err(|_| HttpFault::BadFraming)?;
        if size == 0 {
            // Trailers, ended by an empty line.
            let mut seen = 0usize;
            loop {
                let t = r.line(MAX_CHUNK_LINE)?;
                if t.is_empty() {
                    return Ok(body);
                }
                seen += t.len() + 2;
                if seen > MAX_TRAILER_BYTES {
                    return Err(HttpFault::BadFraming);
                }
            }
        }
        if body.len().checked_add(size).map_or(true, |t| t > max_body) {
            return Err(HttpFault::TooLarge);
        }
        let data = r.take(size)?;
        body.extend_from_slice(&data);
        // Every chunk is followed by CRLF.
        let end = r.line(2)?;
        if !end.is_empty() {
            return Err(HttpFault::BadFraming);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;
    use std::time::Duration;

    fn far() -> Instant {
        Instant::now() + Duration::from_secs(30)
    }

    fn parse(bytes: &[u8], head: bool, max: usize) -> Result<ParsedResponse, HttpFault> {
        read_response(&mut Cursor::new(bytes.to_vec()), head, max, far())
    }

    #[test]
    fn reads_a_content_length_body() {
        let r = parse(b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nX-A: b\r\n\r\nhello", false, 100).unwrap();
        assert_eq!(r.status, 200);
        assert_eq!(r.body, b"hello");
        assert_eq!(r.headers[1], ("X-A".to_string(), "b".to_string()));
    }

    #[test]
    fn reads_a_chunked_body_with_extensions_and_trailers() {
        let raw = b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;x=1\r\nhello\r\n6\r\n world\r\n0\r\nTrailer: v\r\n\r\n";
        assert_eq!(parse(raw, false, 100).unwrap().body, b"hello world");
    }

    #[test]
    fn reads_a_body_that_runs_to_the_end() {
        let r = parse(b"HTTP/1.0 200 OK\r\n\r\nabc", false, 100).unwrap();
        assert_eq!(r.body, b"abc");
    }

    #[test]
    fn redirects_are_returned_not_followed() {
        let r = parse(b"HTTP/1.1 302 Found\r\nLocation: http://evil.test/\r\nContent-Length: 0\r\n\r\n", false, 100).unwrap();
        assert_eq!(r.status, 302);
        assert_eq!(r.headers[0].0, "Location");
    }

    #[test]
    fn head_and_no_content_have_no_body() {
        assert!(parse(b"HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\n", true, 100).unwrap().body.is_empty());
        assert!(parse(b"HTTP/1.1 204 No Content\r\n\r\n", false, 100).unwrap().body.is_empty());
        assert!(parse(b"HTTP/1.1 304 Not Modified\r\n\r\n", false, 100).unwrap().body.is_empty());
    }

    #[test]
    fn skips_100_continue_but_refuses_101() {
        let r = parse(b"HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nx", false, 100).unwrap();
        assert_eq!(r.status, 200);
        assert_eq!(
            parse(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n\r\n", false, 100),
            Err(HttpFault::Upgrade)
        );
    }

    #[test]
    fn a_body_over_the_limit_is_refused_without_reading_it() {
        assert_eq!(parse(b"HTTP/1.1 200 OK\r\nContent-Length: 101\r\n\r\n", false, 100), Err(HttpFault::TooLarge));
        let raw = b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n65\r\n";
        assert_eq!(parse(raw, false, 100), Err(HttpFault::TooLarge));
        let mut long = b"HTTP/1.0 200 OK\r\n\r\n".to_vec();
        long.extend(vec![b'a'; 200]);
        assert_eq!(parse(&long, false, 100), Err(HttpFault::TooLarge));
    }

    #[test]
    fn ambiguous_framing_is_refused() {
        // Two different lengths.
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\nContent-Length: 4\r\n\r\nabcd", false, 100),
            Err(HttpFault::BadFraming)
        );
        // Length and chunked together.
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n", false, 100),
            Err(HttpFault::BadFraming)
        );
        // A coding other than a single "chunked".
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip, chunked\r\n\r\n0\r\n\r\n", false, 100),
            Err(HttpFault::BadFraming)
        );
        // Not a number.
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nContent-Length: +3\r\n\r\nabc", false, 100),
            Err(HttpFault::BadFraming)
        );
        // The same number twice is fine.
        assert_eq!(parse(b"HTTP/1.1 200 OK\r\nContent-Length: 3, 3\r\n\r\nabc", false, 100).unwrap().body, b"abc");
    }

    #[test]
    fn a_short_body_is_a_truncation() {
        assert_eq!(parse(b"HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc", false, 100), Err(HttpFault::Truncated));
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhel", false, 100),
            Err(HttpFault::Truncated)
        );
        assert_eq!(parse(b"HTTP/1.1 200 OK\r\nContent-Le", false, 100), Err(HttpFault::Truncated));
    }

    #[test]
    fn bad_chunks_are_refused() {
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\nabc\r\n0\r\n\r\n", false, 100),
            Err(HttpFault::BadFraming)
        );
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabcXX0\r\n\r\n", false, 100),
            Err(HttpFault::BadFraming)
        );
        assert_eq!(
            parse(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nfffffffff\r\n", false, 100),
            Err(HttpFault::BadFraming)
        );
    }

    #[test]
    fn hostile_heads_are_refused() {
        assert_eq!(parse(b"garbage\r\n\r\n", false, 100), Err(HttpFault::BadHead));
        assert_eq!(parse(b"HTTP/2 200\r\n\r\n", false, 100), Err(HttpFault::BadHead));
        let mut big = b"HTTP/1.1 200 OK\r\n".to_vec();
        for i in 0..200 {
            big.extend_from_slice(format!("H{i}: v\r\n").as_bytes());
        }
        big.extend_from_slice(b"\r\n");
        assert_eq!(parse(&big, false, 100), Err(HttpFault::BadHead));
        let mut huge = b"HTTP/1.1 200 OK\r\nX: ".to_vec();
        huge.extend(vec![b'a'; MAX_HEAD_BYTES + 10]);
        assert_eq!(parse(&huge, false, 100), Err(HttpFault::BadHead));
    }

    #[test]
    fn an_expired_deadline_stops_reading() {
        let mut c = Cursor::new(b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello".to_vec());
        let past = Instant::now() - Duration::from_secs(1);
        assert_eq!(read_response(&mut c, false, 100, past), Err(HttpFault::Timeout));
    }

    #[test]
    fn arbitrary_bytes_never_panic() {
        // A cheap stand-in for a fuzzer: a deterministic spread of inputs.
        let mut seed: u32 = 0x1234_5678;
        for _ in 0..3000 {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            let len = (seed >> 24) as usize;
            let mut bytes = Vec::with_capacity(len + 20);
            bytes.extend_from_slice(b"HTTP/1.1 200 OK\r\n");
            for _ in 0..len {
                seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
                bytes.push((seed >> 16) as u8);
            }
            let _ = parse(&bytes, false, 64);
        }
    }
}
