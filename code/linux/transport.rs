// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::time::{Duration, Instant};

fn invalid() -> io::Error {
    io::ErrorKind::InvalidData.into()
}

fn remaining(deadline: Instant) -> io::Result<Duration> {
    deadline
        .checked_duration_since(Instant::now())
        .filter(|t| !t.is_zero())
        .ok_or_else(|| io::ErrorKind::TimedOut.into())
}

// Never let a partial line, NUL, invalid UTF-8 or unbounded read reach NIL.
// Recompute the absolute deadline even when the peer sends one byte at a time.
pub fn receive(peer: &mut UnixStream, deadline: Instant, limit: usize) -> io::Result<Vec<u8>> {
    let mut result = Vec::new();
    let mut bytes = [0u8; 8192];
    loop {
        peer.set_read_timeout(Some(remaining(deadline)?))?;
        let n = peer.read(&mut bytes)?;
        if n == 0 || result.len() + n > limit + 1 || bytes[..n].contains(&0) {
            return Err(invalid());
        }
        result.extend_from_slice(&bytes[..n]);
        if let Some(end) = bytes[..n].iter().position(|b| *b == b'\n') {
            if end + 1 != n || std::str::from_utf8(&result).is_err() {
                return Err(invalid());
            }
            remaining(deadline)?;
            return Ok(result);
        }
    }
}

pub fn send(peer: &mut UnixStream, deadline: Instant, mut bytes: &[u8]) -> io::Result<()> {
    while !bytes.is_empty() {
        peer.set_write_timeout(Some(remaining(deadline)?))?;
        let n = peer.write(bytes)?;
        if n == 0 {
            return Err(invalid());
        }
        bytes = &bytes[n..];
    }
    remaining(deadline)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::Shutdown;

    fn read_response(bytes: &[u8], max: usize) -> io::Result<Vec<u8>> {
        let (mut host, mut worker) = UnixStream::pair()?;
        let deadline = Instant::now() + Duration::from_secs(1);
        send(&mut worker, deadline, bytes)?;
        worker.shutdown(Shutdown::Write)?;
        receive(&mut host, deadline, max)
    }

    #[test]
    fn one_complete_bounded_line() {
        let mut frame = vec![b'x'; 32_768];
        frame.push(b'\n');
        assert_eq!(read_response(&frame, 32_768).unwrap(), frame);
        assert!(read_response(&frame, 32_767).is_err());
        for bytes in [&b"part"[..], b"broken\0\n", b"\xff\n", b"A\nB\n", b""] {
            assert!(read_response(bytes, 12).is_err());
        }
    }

    #[test]
    fn absolute_read_and_write_deadlines() {
        let (mut host, mut worker) = UnixStream::pair().unwrap();
        worker.write_all(b"partial").unwrap();
        let soon = Instant::now() + Duration::from_millis(40);
        assert!(receive(&mut host, soon, 16).is_err());
        let soon = Instant::now() + Duration::from_millis(40);
        assert!(send(&mut worker, soon, &vec![1; 2_097_152]).is_err());
        let expired = Instant::now() - Duration::from_millis(1);
        assert!(receive(&mut host, expired, 10).is_err());
        assert!(send(&mut host, expired, b"").is_err());
    }
}
