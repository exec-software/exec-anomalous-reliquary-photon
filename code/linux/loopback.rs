// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! An opt-in, single-origin GET for local development fixtures. Only the
//! broker opens a socket. No resolver, proxy, cookie jar or profile is used.

use std::io::{self, BufRead, BufReader, ErrorKind, Read, Write};
use std::net::{Ipv4Addr, SocketAddr, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

const PREFIX: &str = "http://127.0.0.1:";
const MAX_URL: usize = 2048;
const MAX_HTML: usize = 65_536;
const MAX_HEAD: usize = 16_384;
// Headers and chunk framing have separate budgets. One extra byte lets
// the decoder detect excess content when the connection delimits a body.
const MAX_WIRE: u64 = (2 * MAX_HEAD + MAX_HTML + 1) as u64;
const MAX_REDIRECTS: usize = 4;
const TIMEOUT: Duration = Duration::from_secs(5);
const SLICE: Duration = Duration::from_millis(100);

fn invalid() -> io::Error {
    ErrorKind::InvalidData.into()
}

fn denied() -> io::Error {
    ErrorKind::PermissionDenied.into()
}

// Keep the address that actually reaches connect() separate from every
// server-supplied string. Even an absolute Location can only change target.
struct Origin {
    port: u16,
    name: String,
}

impl Origin {
    fn parse(bytes: &[u8]) -> io::Result<(Self, String)> {
        if bytes.len() > MAX_URL {
            return Err(invalid());
        }
        let url = std::str::from_utf8(bytes).map_err(|_| invalid())?;
        let rest = url.strip_prefix(PREFIX).ok_or_else(denied)?;
        let (digits, path) = rest.split_at(rest.find(['/', '?']).unwrap_or(rest.len()));
        let port = digits.parse::<u16>().map_err(|_| invalid())?;
        if port < 1024 || digits != port.to_string() {
            return Err(invalid());
        }
        let origin = Self {
            port,
            name: format!("{PREFIX}{port}"),
        };
        let target = origin.resolve("/", path)?;
        Ok((origin, target))
    }

    fn resolve(&self, base: &str, reference: &str) -> io::Result<String> {
        if reference.len() > MAX_URL {
            return Err(invalid());
        }
        let base = base.split('?').next().unwrap();
        let target = if let Some(tail) = reference.strip_prefix(&self.name) {
            if !tail.is_empty() && !tail.starts_with(['/', '?']) {
                return Err(denied());
            }
            if tail.starts_with('/') {
                tail.to_owned()
            } else {
                format!("/{tail}")
            }
        } else if reference.starts_with('/') {
            reference.to_owned()
        } else if reference.starts_with('?') || reference.is_empty() {
            format!("{base}{reference}")
        } else {
            if reference.split(['/', '?']).next().unwrap().contains(':') {
                return Err(denied());
            }
            let directory = base.rsplit_once('/').unwrap().0;
            format!("{directory}/{reference}")
        };
        let (path, query) = target.split_at(target.find('?').unwrap_or(target.len()));
        if path.starts_with("//") {
            return Err(denied());
        }
        if path.contains("//") {
            return Err(invalid());
        }
        let mut bytes = target.bytes().enumerate();
        while let Some((i, b)) = bytes.next() {
            if b == b'%' {
                let hex = |(_, c): (usize, u8)| (c as char).to_digit(16);
                let high = bytes.next().and_then(hex).ok_or_else(invalid)?;
                let low = bytes.next().and_then(hex).ok_or_else(invalid)?;
                let escaped = (high * 16 + low) as u8;
                if escaped.is_ascii_control()
                    || escaped == b'\\'
                    || (i < path.len() && matches!(escaped, b'.' | b'/'))
                {
                    return Err(invalid());
                }
            } else if !b.is_ascii_alphanumeric() && !b"-._~!$&'()*+,;=:@/?".contains(&b) {
                return Err(invalid());
            }
        }
        let mut parts = Vec::new();
        for part in path[1..].split('/') {
            match part {
                "." => (),
                ".." => {
                    parts.pop();
                }
                other => parts.push(other),
            }
        }
        if path.ends_with("/.") || path.ends_with("/..") {
            parts.push("");
        }
        let normalized = format!("/{}{query}", parts.join("/"));
        if self.name.len() + normalized.len() > MAX_URL {
            return Err(invalid());
        }
        Ok(normalized)
    }
}

pub fn validate(url: &[u8]) -> io::Result<String> {
    Ok(Origin::parse(url)?.0.name)
}

// Only network documents get active links. Fragment scrolling is not
// implemented, and a fragment alone must never trigger another GET.
pub fn link(base: &str, reference: &str) -> io::Result<String> {
    if reference.len() > MAX_URL || reference.bytes().any(|b| b.is_ascii_control()) {
        return Err(invalid());
    }
    let reference = reference.split('#').next().unwrap();
    if reference.is_empty() {
        return Err(invalid());
    }
    let (origin, path) = Origin::parse(base.as_bytes())?;
    let target = origin.resolve(&path, reference)?;
    Ok(format!("{}{target}", origin.name))
}

struct Budget<'a> {
    until: Instant,
    cancelled: &'a AtomicBool,
}

impl Budget<'_> {
    fn slice(&self) -> io::Result<Duration> {
        if self.cancelled.load(Ordering::Acquire) {
            return Err(ErrorKind::ConnectionAborted.into());
        }
        let left = self.until.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(ErrorKind::TimedOut.into());
        }
        Ok(left.min(SLICE))
    }
}

// Recheck the same wall clock and cancellation flag on every read, even
// for a peer that trickles one byte per call. Cancellation must not use
// Interrupted, which read_exact would retry indefinitely.
struct Connection<'a> {
    socket: TcpStream,
    budget: &'a Budget<'a>,
}

impl Read for Connection<'_> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        loop {
            self.socket.set_read_timeout(Some(self.budget.slice()?))?;
            match self.socket.read(buf) {
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                    continue
                }
                result => return result,
            }
        }
    }
}

// Count all framing bytes, including line endings, before allocating
// space for the next field. Require CRLF and reject folded headers.
fn line(input: &mut impl BufRead, remaining: &mut usize) -> io::Result<String> {
    let mut bytes = Vec::new();
    let count = input
        .take((*remaining).min(4096) as u64)
        .read_until(b'\n', &mut bytes)?;
    *remaining -= count;
    if !bytes.ends_with(b"\r\n") {
        return Err(invalid());
    }
    bytes.truncate(count - 2);
    if !bytes
        .iter()
        .all(|b| b.is_ascii_graphic() || matches!(b, b' ' | b'\t'))
    {
        return Err(invalid());
    }
    String::from_utf8(bytes).map_err(|_| invalid())
}

fn html_type(value: &str) -> bool {
    let mut fields = value.split(';');
    if !fields
        .next()
        .unwrap()
        .trim()
        .eq_ignore_ascii_case("text/html")
    {
        return false;
    }
    let Some(parameter) = fields.next() else {
        return true;
    };
    let Some((name, charset)) = parameter.split_once('=') else {
        return false;
    };
    fields.next().is_none()
        && name.trim().eq_ignore_ascii_case("charset")
        && (charset.trim().eq_ignore_ascii_case("utf-8")
            || charset.trim().eq_ignore_ascii_case("\"utf-8\""))
}

fn chunks(input: &mut impl BufRead, body: &mut Vec<u8>) -> io::Result<()> {
    let mut overhead = MAX_HEAD;
    loop {
        let size = line(input, &mut overhead)?;
        if size.is_empty() || size.len() > 16 || !size.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(invalid());
        }
        let count = usize::from_str_radix(&size, 16).map_err(|_| invalid())?;
        let start = body.len();
        if count > MAX_HTML - start {
            return Err(invalid());
        }
        body.resize(start + count, 0);
        input.read_exact(&mut body[start..])?;
        if !line(input, &mut overhead)?.is_empty() {
            return Err(invalid());
        }
        if count == 0 {
            return Ok(());
        }
    }
}

enum Response {
    Redirect(String),
    Html(Vec<u8>),
}

fn response(input: &mut impl BufRead) -> io::Result<Response> {
    let mut remaining = MAX_HEAD;
    let status = line(input, &mut remaining)?;
    let mut parts = status.splitn(3, ' ');
    let version = parts.next().unwrap();
    if !matches!(version, "HTTP/1.0" | "HTTP/1.1") {
        return Err(invalid());
    }
    let code = parts.next().ok_or_else(invalid)?;
    let mut fields = std::collections::BTreeMap::new();
    for i in 0..=64 {
        let row = line(input, &mut remaining)?;
        if row.is_empty() {
            break;
        }
        let (key, value) = row.split_once(':').ok_or_else(invalid)?;
        if i == 64
            || key.is_empty()
            || !key
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"!#$%&'*+-.^_`|~".contains(&b))
        {
            return Err(invalid());
        }
        let key = key.to_ascii_lowercase();
        match key.as_str() {
            "location" | "content-type" | "content-length" | "content-encoding"
            | "transfer-encoding" => {
                if fields.insert(key, value.trim().to_owned()).is_some() {
                    return Err(invalid());
                }
            }
            "trailer" => return Err(invalid()),
            _ => (),
        }
    }
    let length = fields.get("content-length");
    let coding = fields.get("transfer-encoding");
    if let Some(value) = coding {
        if length.is_some() || version != "HTTP/1.1" || !value.eq_ignore_ascii_case("chunked") {
            return Err(invalid());
        }
    }
    let mut size = None;
    if let Some(value) = length {
        if !value.bytes().all(|b| b.is_ascii_digit()) {
            return Err(invalid());
        }
        size = Some(value.parse::<usize>().map_err(|_| invalid())?);
    }
    if matches!(code, "301" | "302" | "303" | "307" | "308") {
        let location = fields
            .remove("location")
            .filter(|s| !s.is_empty())
            .ok_or_else(invalid)?;
        return Ok(Response::Redirect(location));
    }
    if code != "200"
        || !fields.get("content-type").map_or(false, |v| html_type(v))
        || fields
            .get("content-encoding")
            .map_or(false, |v| !v.eq_ignore_ascii_case("identity"))
    {
        return Err(invalid());
    }
    let mut body = Vec::new();
    if let Some(n) = size {
        if n > MAX_HTML {
            return Err(invalid());
        }
        body.resize(n, 0);
        input.read_exact(&mut body)?;
    } else if coding.is_some() {
        chunks(input, &mut body)?;
    } else {
        input.take(MAX_HTML as u64 + 1).read_to_end(&mut body)?;
    }
    if body.len() > MAX_HTML || body.contains(&0) || std::str::from_utf8(&body).is_err() {
        return Err(invalid());
    }
    Ok(Response::Html(body))
}

// A host gets one approved numeric endpoint and one request. Return the
// response stream directly so the common decoder can bound reads before
// allocation. No transport can choose a redirect on behalf of the broker.
fn tcp_exchange<'a>(
    address: SocketAddr,
    mut bytes: &[u8],
    budget: &'a Budget<'a>,
) -> io::Result<BufReader<Connection<'a>>> {
    let mut socket = TcpStream::connect_timeout(&address, budget.slice()?)?;
    while !bytes.is_empty() {
        socket.set_write_timeout(Some(budget.slice()?))?;
        match socket.write(bytes) {
            Ok(0) => return Err(ErrorKind::WriteZero.into()),
            Ok(n) => bytes = &bytes[n..],
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => continue,
            Err(e) => return Err(e),
        }
    }
    Ok(BufReader::new(Connection { socket, budget }))
}

fn fetch_with<'a, R: BufRead>(
    url: &[u8],
    budget: &'a Budget<'a>,
    mut exchange: impl FnMut(SocketAddr, &[u8], &'a Budget<'a>) -> io::Result<R>,
) -> io::Result<(Vec<u8>, String)> {
    let (origin, mut target) = Origin::parse(url)?;
    let address = SocketAddr::from((Ipv4Addr::LOCALHOST, origin.port));
    let mut visited = Vec::new();
    loop {
        if visited.len() > MAX_REDIRECTS || visited.contains(&target) {
            return Err(invalid());
        }
        let request = format!(
            "GET {target} HTTP/1.1\r\nHost: {address}\r\nAccept: text/html\r\nConnection: close\r\n\r\n"
        );
        budget.slice()?;
        let mut input = exchange(address, request.as_bytes(), budget)?.take(MAX_WIRE);
        budget.slice()?;
        let result = response(&mut input)?;
        budget.slice()?;
        match result {
            Response::Html(body) => return Ok((body, format!("{}{target}", origin.name))),
            Response::Redirect(location) => {
                let next = origin.resolve(&target, &location)?;
                visited.push(target);
                target = next;
            }
        }
    }
}

pub fn fetch_page(url: &[u8], cancelled: &AtomicBool) -> io::Result<(Vec<u8>, String)> {
    let budget = Budget {
        until: Instant::now() + TIMEOUT,
        cancelled,
    };
    fetch_with(url, &budget, tcp_exchange)
}

#[cfg(test)]
pub fn fetch(url: &[u8], cancelled: &AtomicBool) -> io::Result<Vec<u8>> {
    Ok(fetch_page(url, cancelled)?.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;
    use std::sync::Arc;
    use std::thread;

    #[test]
    fn only_one_literal_origin() {
        let name = "http://127.0.0.1:1024";
        assert_eq!(validate(name.as_bytes()).unwrap(), name);
        let (origin, path) = Origin::parse(b"http://127.0.0.1:65535/a/b/?q=a%20b").unwrap();
        assert_eq!(path, "/a/b/?q=a%20b");
        for (location, expected) in [
            ("?x=2", "/a/b/?x=2"),
            ("../file?version=1", "/a/file?version=1"),
            ("./dir/../", "/a/b/"),
            ("/a/b/../../..", "/"),
            ("http://127.0.0.1:65535", "/"),
            ("http://127.0.0.1:65535/?k", "/?k"),
        ] {
            assert_eq!(origin.resolve(&path, location).unwrap(), expected);
        }
        for other in [
            "http://127.0.0.1:6553/",
            "http://127.0.0.1:655350/",
            "//127.0.0.1:65535/there",
            "https://127.0.0.1:65535/",
            "file:///index",
        ] {
            assert_eq!(
                origin.resolve(&path, other).unwrap_err().kind(),
                ErrorKind::PermissionDenied
            );
        }
        for url in [
            "http://localhost:8080/",
            "HTTP://127.0.0.1:8080/",
            "http://[::1]:8080/",
            "http://127.0.0.1/",
            "http://127.0.0.1:1023/",
            "http://127.0.0.1:65536/",
            "http://127.0.0.1:08080/",
            "http://127.0.0.1:+8080/",
        ] {
            assert!(validate(url.as_bytes()).is_err(), "{url}");
        }
        for bad in [
            "//x", "/a//b", "/x#y", "/a b", "/\\", "/a\tb", "/λ", "/%", "/%1z", "/%0a", "/%2f",
            "/%2e.", "/%5C",
        ] {
            assert!(
                validate(format!("{name}{bad}").as_bytes()).is_err(),
                "{bad}"
            );
        }
        let limit = format!("{name}/{}", "x".repeat(MAX_URL - name.len() - 1));
        assert_eq!(validate(limit.as_bytes()).unwrap(), name);
        assert!(validate(format!("{limit}x").as_bytes()).is_err());
    }

    const HTML: &str = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n";

    #[test]
    fn links_use_the_effective_document_directory_and_drop_fragments() {
        let base = "http://127.0.0.1:1234/dir/index?q=1";
        for (reference, target) in [
            ("page#position", "/dir/page"),
            ("../other?q=%23#section", "/other?q=%23"),
            ("?x=1#two", "/dir/index?x=1"),
            ("/dir/a/./b/../", "/dir/a/"),
            ("http://127.0.0.1:1234#top", "/"),
        ] {
            assert_eq!(
                link(base, reference).unwrap(),
                format!("{PREFIX}1234{target}")
            );
        }
        for bad in [
            "",
            "#",
            "#section",
            "//127.0.0.1:1234/other",
            "http://127.0.0.1:12345/a",
            "http://example.invalid/",
            "javascript:void(0)",
            "/a%2fb",
            "/b#\r\n",
            "two words",
        ] {
            assert!(link(base, bad).is_err(), "{bad:?}");
        }
        assert!(link(base, &format!("/a#{}", "x".repeat(MAX_URL))).is_err());
        assert!(link("http://example.invalid/", "/").is_err());
    }

    const START: &[u8] = b"http://127.0.0.1:1234/initial";

    fn test_budget(cancelled: &AtomicBool) -> Budget<'_> {
        Budget {
            until: Instant::now() + TIMEOUT,
            cancelled,
        }
    }

    #[test]
    fn scripted_exchange_receives_only_checked_hops_and_one_budget() {
        let cancelled = AtomicBool::new(false);
        let budget = test_budget(&cancelled);
        let mut script = [
            (
                "/initial",
                "HTTP/1.1 302 Found\r\nLocation: /docs/one/page\r\n\r\n",
            ),
            (
                "/docs/one/page",
                "HTTP/1.1 307 Go\r\nLocation: ../two?x=2\r\n\r\n",
            ),
            (
                "/docs/two?x=2",
                "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 2\r\n\r\nok",
            ),
        ]
        .into_iter();
        let (body, effective) = fetch_with(START, &budget, |endpoint, request, shared| {
            assert!(std::ptr::eq(shared, &budget));
            assert_eq!(endpoint, SocketAddr::from((Ipv4Addr::LOCALHOST, 1234)));
            let (target, reply) = script.next().expect("unexpected exchange");
            let expected = format!(
                "GET {target} HTTP/1.1\r\nHost: 127.0.0.1:1234\r\nAccept: text/html\r\nConnection: close\r\n\r\n"
            );
            assert_eq!(request, expected.as_bytes());
            Ok(reply.as_bytes())
        }).unwrap();
        assert!(script.next().is_none());
        assert_eq!(body, b"ok");
        assert_eq!(effective, "http://127.0.0.1:1234/docs/two?x=2");
        assert_eq!(
            link(&effective, "next").unwrap(),
            "http://127.0.0.1:1234/docs/next"
        );
    }

    #[test]
    fn scripted_rejections_stop_before_another_exchange() {
        let cancelled = AtomicBool::new(false);
        let budget = test_budget(&cancelled);
        for (reply, reason) in [
            (
                "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:5678/path\r\n\r\n",
                ErrorKind::PermissionDenied,
            ),
            (
                "HTTP/1.1 302 Found\r\nLocation: ./initial\r\n\r\n",
                ErrorKind::InvalidData,
            ),
            (
                "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 65537\r\n\r\n",
                ErrorKind::InvalidData,
            ),
        ] {
            let mut calls = 0;
            let result = fetch_with(START, &budget, |_, _, _| {
                calls += 1;
                Ok(reply.as_bytes())
            });
            assert_eq!(result.unwrap_err().kind(), reason);
            assert_eq!(calls, 1);
        }
        let mut calls = 0;
        let result = fetch_with(START, &budget, |_, _, _| {
            calls += 1;
            let reply = format!("HTTP/1.1 302 Found\r\nLocation: /{calls}\r\n\r\n");
            Ok(io::Cursor::new(reply.into_bytes()))
        });
        assert_eq!(result.unwrap_err().kind(), ErrorKind::InvalidData);
        assert_eq!(calls, MAX_REDIRECTS + 1);
    }

    #[test]
    fn scripted_cancellation_and_expiry_prevent_dispatch_and_delivery() {
        let cancelled = AtomicBool::new(false);
        let mut budget = test_budget(&cancelled);
        budget.until = Instant::now();
        let never = |_: SocketAddr, _: &[u8], _: &Budget<'_>| -> io::Result<&[u8]> {
            panic!("expired or cancelled request reached the transport")
        };
        assert_eq!(
            fetch_with(START, &budget, never).unwrap_err().kind(),
            ErrorKind::TimedOut
        );
        let budget = test_budget(&cancelled);
        let result = fetch_with(START, &budget, |_, _, shared| {
            shared.cancelled.store(true, Ordering::Release);
            Ok(&b"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n\r\nlate"[..])
        });
        assert_eq!(result.unwrap_err().kind(), ErrorKind::ConnectionAborted);
        assert_eq!(
            fetch_with(START, &budget, never).unwrap_err().kind(),
            ErrorKind::ConnectionAborted
        );
    }

    fn page(bytes: &[u8]) -> io::Result<Vec<u8>> {
        let mut reader = bytes;
        match response(&mut reader)? {
            Response::Html(content) => Ok(content),
            Response::Redirect(_) => Err(invalid()),
        }
    }

    #[test]
    fn bounded_html_with_known_framing() {
        assert_eq!(
            page(b"HTTP/1.0 200 OK\r\nContent-Type: TEXT/HTML; Charset=\"UTF-8\"\r\n\r\nintro")
                .unwrap(),
            b"intro"
        );
        let block = "x".repeat(MAX_HTML);
        for body in [
            format!("{HTML}\r\n{block}"),
            format!("{HTML}Content-Length: 65536\r\n\r\n{block}"),
            format!("{HTML}Transfer-Encoding: chunked\r\n\r\n10000\r\n{block}\r\n0\r\n\r\n"),
        ] {
            assert_eq!(page(body.as_bytes()).unwrap(), block.as_bytes());
        }
        let mut split = format!("{HTML}Transfer-Encoding: Chunked\r\n\r\n").into_bytes();
        split.extend_from_slice(b"1\r\n\xce\r\n2\r\n\xbb!\r\n0\r\n\r\n");
        assert_eq!(page(&split).unwrap(), "λ!".as_bytes());
        for body in [
            format!("{HTML}\r\n{block}x"),
            format!("{HTML}Content-Length: 65537\r\n\r\n{block}x"),
            format!("{HTML}Transfer-Encoding: chunked\r\n\r\n10001\r\n{block}x\r\n0\r\n\r\n"),
            format!(
                "{HTML}Transfer-Encoding: chunked\r\n\r\n{}0\r\n\r\n",
                "1\r\nx\r\n".repeat(4096)
            ),
            format!("{HTML}X: {}\r\n\r\n", "a".repeat(4096)),
            format!("{HTML}{}\r\n", "X: 1\r\n".repeat(64)),
            format!(
                "{HTML}{}\r\n",
                format!("X: {}\r\n", "a".repeat(4090)).repeat(4)
            ),
        ] {
            assert!(page(body.as_bytes()).is_err());
        }
    }

    #[test]
    fn refuse_unsupported_or_incomplete_responses() {
        for row in [
            "HTTP/1.1 404 Missing\r\nContent-Type: text/html",
            "HTTP/1.1 200 OK",
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain",
            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=latin1",
            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=UTF-8; charset=UTF-8",
            "HTTP/1.0 200 OK\r\nContent-Type: text/html\r\nTransfer-Encoding: chunked",
        ] {
            assert!(page(format!("{row}\r\n\r\n0\r\n\r\n").as_bytes()).is_err());
        }
        for tail in [
            &b"\r\nx\0y"[..],
            b"\r\n\xfe",
            b"\nhello",
            b"Content-Type: text/html\r\n\r\n",
            b"Content-Encoding: gzip\r\n\r\n",
            b" Content-Length: 0\r\n\r\n",
            b"Content-Length : 0\r\n\r\n",
            b"Content-Length: +2\r\n\r\nhi",
            b"Content-Length: 3\r\n\r\nhi",
            b"Content-Length: 2\r\nContent-Length: 2\r\n\r\nhi",
            b"Content-Length: 0\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",
            b"Transfer-Encoding: chunked\r\n\r\n0\r\n",
            b"Transfer-Encoding: chunked\r\n\r\n1\r\nxx\r\n0\r\n\r\n",
            b"Transfer-Encoding: chunked\r\n\r\n0;foo\r\n\r\n",
            b"Transfer-Encoding: chunked\r\n\r\n0\r\nTrailer: x\r\n\r\n",
        ] {
            assert!(page(&[HTML.as_bytes(), tail].concat()).is_err(), "{tail:?}");
        }
    }

    fn request(listener: &TcpListener, target: &str) -> TcpStream {
        let until = Instant::now() + TIMEOUT;
        listener.set_nonblocking(true).unwrap();
        let socket = loop {
            match listener.accept() {
                Ok((socket, _)) => break socket,
                Err(e) if e.kind() == ErrorKind::WouldBlock && Instant::now() < until => {
                    thread::sleep(Duration::from_millis(1));
                }
                Err(e) => panic!("Waiting for GET {target} failed: {e}"),
            }
        };
        socket.set_nonblocking(false).unwrap();
        socket.set_read_timeout(Some(TIMEOUT)).unwrap();
        let mut input = BufReader::new(socket);
        let mut remaining = MAX_HEAD;
        let host = listener.local_addr().unwrap();
        for expected in [
            format!("GET {target} HTTP/1.1"),
            format!("Host: {host}"),
            "Accept: text/html".into(),
            "Connection: close".into(),
            String::new(),
        ] {
            assert_eq!(line(&mut input, &mut remaining).unwrap(), expected);
        }
        input.into_inner()
    }

    fn chain(locations: &[&str]) -> io::Result<Vec<u8>> {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?;
        let url = format!("http://{}/0", listener.local_addr()?);
        let replies: Vec<_> = locations
            .iter()
            .map(|s| format!("HTTP/1.1 302 Found\r\nLocation: {s}\r\n\r\n"))
            .collect();
        let server = thread::spawn(move || {
            for (i, reply) in replies.iter().enumerate() {
                request(&listener, &format!("/{i}"))
                    .write_all(reply.as_bytes())
                    .unwrap();
            }
            // No further requests may reach this socket after a refusal.
            listener
        });
        let result = fetch(url.as_bytes(), &AtomicBool::new(false));
        let listener = server.join().unwrap();
        assert_eq!(listener.accept().unwrap_err().kind(), ErrorKind::WouldBlock);
        result
    }

    #[test]
    fn redirect_policy_precedes_each_connection() {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let url = format!("http://{}/0", listener.local_addr().unwrap());
        let port_change = format!("http://{}/1", listener.local_addr().unwrap());
        listener.set_nonblocking(true).unwrap();
        assert_eq!(
            chain(&[&port_change]).unwrap_err().kind(),
            ErrorKind::PermissionDenied
        );
        assert_eq!(listener.accept().unwrap_err().kind(), ErrorKind::WouldBlock);
        assert_eq!(
            chain(&["/1", "./0"]).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        assert_eq!(
            chain(&["1", "2", "3", "4", "5"]).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        let server = thread::spawn(move || {
            let address = listener.local_addr().unwrap();
            for (i, location) in [
                "/sub/../1".to_owned(),
                format!("http://{address}/2"),
                "3".into(),
                "./4".into(),
            ]
            .iter()
            .enumerate()
            {
                write!(
                    request(&listener, &format!("/{i}")),
                    "HTTP/1.1 307 Go\r\nLocation: {location}\r\nSet-Cookie: color=blue\r\n\r\n"
                )
                .unwrap();
            }
            write!(
                request(&listener, "/4"),
                "{HTML}Content-Length: 4\r\n\r\ndone"
            )
            .unwrap();
        });
        let (body, effective) = fetch_page(url.as_bytes(), &AtomicBool::new(false)).unwrap();
        assert_eq!(body, b"done");
        assert_eq!(effective, format!("{}/4", url.strip_suffix("/0").unwrap()));
        server.join().unwrap();
    }

    #[test]
    fn cancel_a_blocked_body_and_enforce_the_deadline() {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let url = format!("http://{}/slow", listener.local_addr().unwrap());
        let cancelled = Arc::new(AtomicBool::new(false));
        let cancel = cancelled.clone();
        let server = thread::spawn(move || {
            let mut socket = request(&listener, "/slow");
            write!(socket, "{HTML}Content-Length: 2\r\n\r\na").unwrap();
            thread::sleep(Duration::from_millis(35));
            cancel.store(true, Ordering::Release);
            match socket.read(&mut [0]) {
                Ok(0) => (),
                Err(e) if e.kind() == ErrorKind::ConnectionReset => (),
                result => panic!("Expected the cancelled connection to close, got {result:?}"),
            }
        });
        assert_eq!(
            fetch(url.as_bytes(), &cancelled).unwrap_err().kind(),
            ErrorKind::ConnectionAborted
        );
        server.join().unwrap();

        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let socket = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        let cancelled = AtomicBool::new(false);
        let budget = Budget {
            until: Instant::now() + Duration::from_millis(30),
            cancelled: &cancelled,
        };
        let mut stream = Connection {
            socket,
            budget: &budget,
        };
        assert_eq!(
            stream.read(&mut [0]).unwrap_err().kind(),
            ErrorKind::TimedOut
        );
    }
}
