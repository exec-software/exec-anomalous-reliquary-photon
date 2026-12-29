// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! Linux process adapter for the native Ny entry. The host keeps its PID,
//! window and file chooser. A fresh, single-threaded executable processes
//! document bytes. The broker bounds the transport before Ny decodes it.

mod sandbox;

use std::ffi::{c_char, c_int, CStr, CString};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::Shutdown;
use std::os::fd::{AsRawFd, OwnedFd};
use std::os::unix::net::UnixStream;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

const FRAME: usize = 524_288;
const ACTIVE: Duration = Duration::from_secs(30);
const REQUEST: Duration = Duration::from_secs(5);
const OUTPUT: usize = 16 * 1024 * 1024;

extern "C" {
    fn ny_entry(argc: c_int, argv: *mut *mut c_char) -> c_int;
    fn dup2(old_fd: c_int, new_fd: c_int) -> c_int;
    fn dup(fd: c_int) -> c_int;
    fn close(fd: c_int) -> c_int;
    fn prctl(option: c_int, ...) -> c_int;
    fn getppid() -> c_int;
}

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
fn receive(peer: &mut UnixStream, deadline: Instant, limit: usize) -> io::Result<Vec<u8>> {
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
            return Ok(result);
        }
    }
}

fn send(peer: &mut UnixStream, deadline: Instant, mut bytes: &[u8]) -> io::Result<()> {
    while !bytes.is_empty() {
        peer.set_write_timeout(Some(remaining(deadline)?))?;
        let n = peer.write(bytes)?;
        if n == 0 {
            return Err(invalid());
        }
        bytes = &bytes[n..];
    }
    Ok(())
}

struct Worker(Child);

impl Drop for Worker {
    fn drop(&mut self) {
        // No timeout, parser error, or closed window may leave a live child.
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn launch(length: usize, scripts: &str) -> io::Result<(Worker, UnixStream)> {
    let (host, worker) = UnixStream::pair()?;
    let child = Command::new("/proc/self/exe")
        .env_clear()
        .current_dir("/")
        .arg("--worker")
        .arg(length.to_string())
        .arg(scripts)
        .arg(std::process::id().to_string())
        .stdin(Stdio::from(OwnedFd::from(worker.try_clone()?)))
        .stdout(Stdio::from(OwnedFd::from(worker)))
        .stderr(Stdio::null())
        .spawn()?;
    Ok((Worker(child), host))
}

fn serve(host: UnixStream) -> io::Result<Vec<u8>> {
    let mut input = BufReader::new(host);
    let mut header = String::new();
    if input.read_line(&mut header)? == 0 {
        // The host rejected a file or CLI option before requesting a worker.
        return Ok(Vec::new());
    }
    let fields: Vec<_> = header.trim_end().split(' ').collect();
    let ["Q1", mode @ ("preview" | "render"), scripts @ ("0" | "1"), size] = fields.as_slice()
    else {
        return Err(invalid());
    };
    let length = size.parse::<usize>().map_err(|_| invalid())?;
    if length > 65536 {
        return Err(invalid());
    }
    let mut source = vec![0; length + 1];
    input.read_exact(&mut source[..length])?;
    source[length] = b'\n';

    let mut active = ACTIVE;
    let mut output = OUTPUT;
    let mut start = Instant::now();
    let (_child, mut peer) = launch(length, scripts)?;
    let deadline = start + REQUEST;
    if receive(&mut peer, deadline, 2)? != b"R1\n" {
        return Err(invalid());
    }
    send(&mut peer, deadline, &source)?;

    let mut width = String::new();
    loop {
        width.clear();
        if input.read_line(&mut width)? == 0 {
            return Ok(Vec::new());
        }
        if width.len() > 5 {
            return Err(invalid());
        }
        let deadline = start + active.min(REQUEST);
        send(&mut peer, deadline, width.as_bytes())?;
        let line = receive(&mut peer, deadline, FRAME)?;
        active = active.checked_sub(start.elapsed()).ok_or_else(invalid)?;
        output = output.checked_sub(line.len()).ok_or_else(invalid)?;
        input.get_mut().write_all(&line)?;
        if *mode == "render" {
            // Only the trusted Ny painter can write to this endpoint. A
            // worker response can never be forwarded to the user's file.
            drop(_child);
            let mut svg = Vec::new();
            input.take(2_097_153).read_to_end(&mut svg)?;
            if svg.len() > 2_097_152 {
                return Err(invalid());
            }
            return Ok(svg);
        }
        // Time spent waiting for the user to resize does not count as work.
        if input.fill_buf()?.is_empty() {
            return Ok(Vec::new());
        }
        start = Instant::now();
    }
}

fn enter_ny(args: &mut [*mut c_char]) -> i32 {
    // Ny's generated C entry receives a null-terminated argv for this call.
    unsafe { ny_entry((args.len() - 1) as i32, args.as_mut_ptr()) }
}

fn supervise(args: &mut Vec<*mut c_char>) -> io::Result<i32> {
    let (channel, host) = UnixStream::pair()?;
    let saved = unsafe { dup(1) };
    if saved < 0 {
        return Err(io::Error::last_os_error());
    }
    // This command is a dedicated process. Reserve stdin and stdout for
    // the host's private messages and retain the real stdout for final SVG.
    if unsafe { dup2(channel.as_raw_fd(), 0) < 0 || dup2(channel.as_raw_fd(), 1) < 0 } {
        return Err(io::Error::last_os_error());
    }
    let task = std::thread::Builder::new().spawn(move || serve(host))?;
    let role = CString::new("--host").unwrap();
    args.insert(1, role.as_ptr() as *mut c_char);
    let status = enter_ny(args);
    let _ = channel.shutdown(Shutdown::Both);
    if unsafe { dup2(saved, 1) } < 0 {
        return Err(io::Error::last_os_error());
    }
    unsafe {
        close(saved);
    }
    let svg = task.join().map_err(|_| invalid())??;
    if status == 0 && !svg.is_empty() {
        io::stdout().lock().write_all(&svg)?;
    }
    Ok(status)
}

#[cfg(not(test))]
#[no_mangle]
pub unsafe extern "C" fn main(argc: c_int, argv: *mut *mut c_char) -> c_int {
    let mut args = std::slice::from_raw_parts(argv, argc as usize + 1).to_vec();
    if argc == 5 && CStr::from_ptr(args[1]).to_bytes() == b"--worker" {
        let parent = CStr::from_ptr(args[4]).to_bytes();
        // PR_SET_PDEATHSIG, plus a post-registration check for a lost parent.
        if prctl(1, 9usize, 0usize, 0usize, 0usize) != 0
            || getppid().to_string().as_bytes() != parent
            || sandbox::confine().is_err()
            || io::stdout().lock().write_all(b"R1\n").is_err()
        {
            return 1;
        }
        return enter_ny(&mut args);
    }
    supervise(&mut args).unwrap_or_else(|_| {
        eprintln!("Photon engine — the isolated renderer could not complete the request.");
        1
    })
}
