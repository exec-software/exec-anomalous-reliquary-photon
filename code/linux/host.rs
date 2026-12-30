// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! Linux process adapter for the native Ny entry. The host keeps its PID,
//! window and input file. A fresh, single-threaded executable processes
//! document bytes. The broker bounds the transport before Ny decodes it.

mod loopback;
mod navigation;
mod panels;
mod sandbox;
mod transport;

use transport::{receive, send};

use std::ffi::{c_char, c_int, CStr, CString};
use std::fs::{File, OpenOptions};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::Shutdown;
use std::os::fd::{AsFd, AsRawFd, IntoRawFd, OwnedFd};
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
    fn prctl(option: c_int, ...) -> c_int;
    fn getppid() -> c_int;
}

fn invalid() -> io::Error {
    io::ErrorKind::InvalidData.into()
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

// The standalone preview and every panel use the same admission, budgets
// and transport. The first deadline covers process startup and preparation.
struct Renderer {
    worker: Worker,
    peer: UnixStream,
    active: Duration,
    output: usize,
}

impl Renderer {
    fn new(length: usize, scripts: &str) -> io::Result<Self> {
        let (worker, peer) = launch(length, scripts)?;
        Ok(Self {
            worker,
            peer,
            active: ACTIVE,
            output: OUTPUT,
        })
    }

    fn prepare(&mut self, source: &[u8], start: Instant) -> io::Result<()> {
        let deadline = start + REQUEST;
        if receive(&mut self.peer, deadline, 2)? != b"R1\n" {
            return Err(invalid());
        }
        send(&mut self.peer, deadline, source)
    }

    fn frame(&mut self, width: &[u8], start: Instant) -> io::Result<Vec<u8>> {
        let deadline = start + self.active.min(REQUEST);
        send(&mut self.peer, deadline, width)?;
        let line = receive(&mut self.peer, deadline, FRAME)?;
        self.active = self
            .active
            .checked_sub(start.elapsed())
            .ok_or_else(invalid)?;
        self.output = self.output.checked_sub(line.len()).ok_or_else(invalid)?;
        Ok(line)
    }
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

    let mut start = Instant::now();
    let mut renderer = Renderer::new(length, scripts)?;
    renderer.prepare(&source, start)?;

    let mut width = String::new();
    loop {
        width.clear();
        if input.read_line(&mut width)? == 0 {
            return Ok(Vec::new());
        }
        if width.len() > 5 {
            return Err(invalid());
        }
        let line = renderer.frame(width.as_bytes(), start)?;
        input.get_mut().write_all(&line)?;
        if *mode == "render" {
            // Only the trusted Ny painter can write to this endpoint. A
            // worker response can never be forwarded to the user's file.
            drop(renderer);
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

fn reserve_stdio() -> io::Result<()> {
    // Desktop launchers may leave any of descriptors 0–2 closed. Reserve
    // all three before allocating sockets so dup2 cannot replace a peer.
    loop {
        let null = OpenOptions::new()
            .read(true)
            .write(true)
            .open("/dev/null")?;
        if null.as_raw_fd() >= 3 {
            break;
        }
        let _ = null.into_raw_fd();
    }
    Ok(())
}

fn supervise(args: &mut Vec<*mut c_char>) -> io::Result<i32> {
    reserve_stdio()?;
    let mut output = File::from(io::stdout().as_fd().try_clone_to_owned()?);
    let (channel, host) = UnixStream::pair()?;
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
    let svg = task.join().map_err(|_| invalid())??;
    if status == 0 && !svg.is_empty() {
        output.write_all(&svg)?;
    }
    Ok(status)
}

#[cfg_attr(not(test), no_mangle)]
pub unsafe extern "C" fn main(argc: c_int, argv: *mut *mut c_char) -> c_int {
    let mut args = std::slice::from_raw_parts(argv, argc as usize + 1).to_vec();
    let role = if argc > 1 {
        CStr::from_ptr(args[1]).to_bytes()
    } else {
        b""
    };
    if role == b"--panels" || role == b"--loopback-panels" {
        use std::os::unix::ffi::OsStrExt;
        let fields: Vec<_> = args[2..argc as usize]
            .iter()
            .map(|&arg| std::ffi::OsStr::from_bytes(CStr::from_ptr(arg).to_bytes()))
            .collect();
        if let Err(error) = panels::enter(&fields, role == b"--loopback-panels") {
            if role == b"--loopback-panels" && error.kind() == io::ErrorKind::InvalidInput {
                eprintln!("Photon — use photon loopback http://127.0.0.1:PORT/path with a port from 1024 to 65535.");
            } else {
                eprintln!("Photon — could not launch the document workspace.");
            }
        }
        return 1;
    }
    if role == b"--panel-broker" {
        let network = argc == 4 && CStr::from_ptr(args[3]).to_bytes() == b"--loopback";
        if argc != 3 && !network {
            return 1;
        }
        return i32::from(panels::run(CStr::from_ptr(args[2]).to_bytes(), network).is_err());
    }
    if argc == 5 && role == b"--worker" {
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
