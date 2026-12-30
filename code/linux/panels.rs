// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! The workspace UI talks only to the broker. Each live generation owns
//! one supervised worker thread, one requested width and at most one reply.
//! No poll, close or resize waits for a renderer to finish.

use super::navigation::{Bindings, Navigation};
use super::{getppid, invalid, loopback, reserve_stdio, Renderer};
use std::collections::VecDeque;
use std::ffi::OsStr;
use std::io::{self, BufRead, Read, Write};
use std::net::Shutdown;
use std::os::fd::OwnedFd;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::net::UnixStream;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

const LIMIT: usize = 15;
pub fn enter(args: &[&OsStr], network: bool) -> io::Result<()> {
    let mut gui = Command::new(*args.first().ok_or_else(invalid)?);
    let mut relay_command = Command::new("/proc/self/exe");
    relay_command
        .arg("--panel-broker")
        .arg(std::process::id().to_string());
    reserve_stdio()?;
    let (mut ui, relay) = UnixStream::pair()?;
    let args_for_ui = args.get(1..4).ok_or_else(invalid)?;
    gui.args(args_for_ui).arg("--panel-host");
    if network {
        let usage = || io::Error::from(io::ErrorKind::InvalidInput);
        if args.len() != 5 {
            return Err(usage());
        }
        let url = args[4].as_bytes();
        let origin = loopback::validate(url).map_err(|_| usage())?;
        // Send the authorized target once, before handing the socket to
        // the UI. No path or query remains in the broker or GUI argv.
        ui.write_all(&(url.len() as u16).to_be_bytes())?;
        ui.write_all(url)?;
        relay_command.arg("--loopback");
        gui.arg("--loopback").arg(origin);
    } else {
        if !(args.len() == 5 || (args.len() == 6 && args[4] == "--scripts")) {
            return Err(invalid());
        }
        gui.args(&args[4..]);
    }
    let mut broker = relay_command
        .env_clear()
        .current_dir("/")
        .stdin(Stdio::from(OwnedFd::from(relay.try_clone()?)))
        .stdout(Stdio::from(OwnedFd::from(relay)))
        .stderr(Stdio::null())
        .spawn()?;
    // Preserve the launcher's PID for GTK. The browser's channel constructor
    // restores CLOEXEC on 0 and 1 before the UI can launch any web process.
    let error = gui
        .env("PHOTON_PANEL_CHANNEL", "1")
        .stdin(Stdio::from(OwnedFd::from(ui.try_clone()?)))
        .stdout(Stdio::from(OwnedFd::from(ui)))
        .exec();
    let _ = broker.kill();
    let _ = broker.wait();
    Err(error)
}

enum Input {
    Local(Vec<u8>, bool),
    Loopback(String),
}

enum Failure {
    Renderer,
    Fetch,
    Redirect,
    Timeout,
}

impl Failure {
    fn reply(&self) -> &'static [u8] {
        match self {
            Self::Renderer => b"E1\n",
            Self::Fetch => b"N1\n",
            Self::Redirect => b"N2\n",
            Self::Timeout => b"N3\n",
        }
    }
}

impl Input {
    fn run(self, slot: &Mutex<Slot>, cancelled: &AtomicBool) -> Result<(), Failure> {
        if cancelled.load(Ordering::Acquire) {
            return Ok(());
        }
        let (mut bytes, scripts, base) =
            match self {
                Self::Local(bytes, scripts) => (bytes, scripts, None),
                Self::Loopback(url) => {
                    let (body, effective) = loopback::fetch_page(url.as_bytes(), cancelled)
                        .map_err(|err| match err.kind() {
                            io::ErrorKind::PermissionDenied => Failure::Redirect,
                            io::ErrorKind::TimedOut => Failure::Timeout,
                            _ => Failure::Fetch,
                        })?;
                    (body, false, Some(effective))
                }
            };
        if cancelled.load(Ordering::Acquire) {
            return Ok(());
        }
        // A worker receives source bytes only after acknowledging confinement.
        // The last newline is a delimiter outside the declared source length.
        bytes.push(b'\n');
        render(
            slot,
            if scripts { "1" } else { "0" },
            &bytes,
            base.as_deref(),
        )
        .map_err(|_| Failure::Renderer)
    }
}

enum State {
    Pending,
    Idle,
    Ready(Vec<u8>, Bindings),
    Failed(Failure),
    Closed,
}

struct Slot {
    width: u16,
    state: State,
    interrupt: Option<UnixStream>,
}

struct Panel {
    id: u64,
    slot: Arc<Mutex<Slot>>,
    task: Option<JoinHandle<()>>,
    cancelled: Arc<AtomicBool>,
}

fn render(slot: &Mutex<Slot>, scripts: &str, source: &[u8], base: Option<&str>) -> io::Result<()> {
    let mut start = Instant::now();
    let mut renderer = Renderer::new(source.len() - 1, scripts)?;
    {
        let mut current = slot.lock().unwrap();
        if matches!(current.state, State::Closed) {
            return Ok(());
        }
        current.interrupt = Some(renderer.peer.try_clone()?);
    }
    renderer.prepare(source, start)?;
    loop {
        let width = {
            let mut current = slot.lock().unwrap();
            match current.state {
                State::Closed => return Ok(()),
                State::Pending => {
                    current.state = State::Idle;
                    current.width
                }
                _ => {
                    drop(current);
                    // Detect a crash even when there are no resize commands.
                    if renderer.worker.0.try_wait()?.is_some() {
                        return Err(invalid());
                    }
                    thread::park_timeout(Duration::from_millis(100));
                    start = Instant::now();
                    continue;
                }
            }
        };
        let mode = if base.is_some() { "links " } else { "" };
        let line = renderer.frame(format!("{mode}{width}\n").as_bytes(), start)?;
        let (bindings, line) = if let Some(url) = base {
            Bindings::decode(url, line)?
        } else if line.starts_with(b"P1|") || line == b"L1\n" {
            (Bindings::default(), line)
        } else {
            return Err(invalid());
        };
        let mut current = slot.lock().unwrap();
        if matches!(current.state, State::Closed) {
            return Ok(());
        }
        if current.width == width {
            current.state = State::Ready(line, bindings);
        }
        start = Instant::now();
    }
}

impl Panel {
    fn new(id: u64, width: u16) -> Self {
        let slot = Arc::new(Mutex::new(Slot {
            width,
            state: State::Pending,
            interrupt: None,
        }));
        Self {
            id,
            slot,
            task: None,
            cancelled: Arc::new(AtomicBool::new(false)),
        }
    }

    fn start(&mut self, input: Input) {
        let cancelled = self.cancelled.clone();
        let shared = self.slot.clone();
        self.task = thread::Builder::new()
            .spawn(move || {
                if let Err(reason) = input.run(&shared, &cancelled) {
                    let mut slot = shared.lock().unwrap();
                    if !matches!(slot.state, State::Closed) {
                        slot.state = State::Failed(reason);
                    }
                }
            })
            .ok();
        if self.task.is_none() {
            self.slot.lock().unwrap().state = State::Failed(Failure::Renderer);
        }
    }

    fn resize(&self, width: u16) {
        let mut current = self.slot.lock().unwrap();
        current.width = width;
        if !matches!(current.state, State::Failed(_)) {
            current.state = State::Pending;
            if let Some(task) = &self.task {
                task.thread().unpark();
            }
        }
    }

    fn close(self) -> Option<JoinHandle<()>> {
        self.cancelled.store(true, Ordering::Release);
        let mut current = self.slot.lock().unwrap();
        current.state = State::Closed;
        if let Some(peer) = current.interrupt.take() {
            // Wake even a blocked frame read. The renderer thread owns the
            // child guard, so it always kills and waits for its own child.
            let _ = peer.shutdown(Shutdown::Both);
        }
        if let Some(task) = &self.task {
            task.thread().unpark();
        }
        self.task
    }
}

#[derive(Default)]
struct Workspace {
    navigation: Option<Navigation>,
    panels: VecDeque<Panel>,
    retiring: Vec<JoinHandle<()>>,
}

impl Workspace {
    fn start(&mut self, id: u64, width: u16, input: Input) -> io::Result<()> {
        // Keep capacity failures local too. Bound the queue for rejected
        // requests in case the trusted UI stops consuming its responses.
        if self.panels.len() >= 2 * LIMIT || self.panels.iter().any(|p| p.id == id) {
            return Err(invalid());
        }
        let mut panel = Panel::new(id, width);
        if self.panels.iter().filter(|p| p.task.is_some()).count() >= LIMIT
            || self.retiring.len() >= LIMIT
            || matches!(&input, Input::Local(bytes, _) if bytes.contains(&0))
        {
            panel.slot.lock().unwrap().state = State::Failed(Failure::Renderer);
        } else {
            panel.start(input);
        }
        self.panels.push_back(panel);
        Ok(())
    }

    fn remove(&mut self, panel: Panel) {
        if let Some(nav) = &mut self.navigation {
            nav.clear(panel.id);
        }
        if let Some(task) = panel.close() {
            self.retiring.push(task);
        }
    }

    fn poll(&mut self, out: &mut impl Write) -> io::Result<()> {
        // Rotate on every completed response to keep a resizing panel from
        // starving its neighbours. No slot lock is held during output.
        for _ in 0..self.panels.len() {
            let panel = self.panels.pop_front().unwrap();
            let (width, state) = {
                let mut slot = panel.slot.lock().unwrap();
                let outcome = match slot.state {
                    State::Ready(..) | State::Failed(_) => {
                        std::mem::replace(&mut slot.state, State::Idle)
                    }
                    _ => State::Idle,
                };
                (slot.width, outcome)
            };
            let id = panel.id;
            match state {
                State::Ready(frame, bindings) => {
                    if let Some(nav) = &mut self.navigation {
                        nav.publish(id, width, bindings);
                    }
                    self.panels.push_back(panel);
                    write!(out, "{id} {width} ")?;
                    return out.write_all(&frame);
                }
                State::Failed(reason) => {
                    self.remove(panel);
                    write!(out, "{id} {width} ")?;
                    return out.write_all(reason.reply());
                }
                _ => self.panels.push_back(panel),
            }
        }
        out.write_all(b"-\n")
    }
}

impl Drop for Workspace {
    fn drop(&mut self) {
        while let Some(panel) = self.panels.pop_front() {
            self.remove(panel);
        }
        for task in self.retiring.drain(..) {
            let _ = task.join();
        }
    }
}

fn number(value: &str, min: u64, max: u64) -> io::Result<u64> {
    let n = value.parse::<u64>().map_err(|_| invalid())?;
    if !(min..=max).contains(&n) || n.to_string() != value {
        return Err(invalid());
    }
    Ok(n)
}

fn handle(mut input: impl BufRead, mut out: impl Write, network: bool) -> io::Result<()> {
    let navigation = if network {
        let mut count = [0u8; 2];
        input.read_exact(&mut count)?;
        let size = u16::from_be_bytes(count) as usize;
        if !(1..=2048).contains(&size) {
            return Err(invalid());
        }
        let mut url = vec![0; size];
        input.read_exact(&mut url)?;
        Some(Navigation::new(url)?)
    } else {
        None
    };
    let mut workspace = Workspace {
        navigation,
        panels: VecDeque::new(),
        retiring: Vec::new(),
    };
    let mut header = String::new();
    loop {
        workspace.retiring.retain(|task| !task.is_finished());
        header.clear();
        if (&mut input).take(96).read_line(&mut header)? == 0 {
            return Ok(());
        }
        let command = header.strip_suffix('\n').ok_or_else(invalid)?;
        let fields: Vec<_> = command.split(' ').collect();
        match fields.as_slice() {
            ["hello"] => out.write_all(b"READY\n")?,
            ["poll"] => workspace.poll(&mut out)?,
            ["start", id, scripts @ ("0" | "1"), len, width] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 160, 2048)? as u16;
                let len = number(len, 0, 65536)? as usize;
                let mut source = vec![0; len];
                input.read_exact(&mut source)?;
                workspace.start(id, width, Input::Local(source, *scripts == "1"))?;
            }
            // Only the launch origin gets a navigation session. Dismissal
            // permanently releases its addresses while file panels stay live.
            ["forget"] => workspace.navigation = None,
            ["travel", id, width, action] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 0, 2048)? as u16;
                let nav = workspace.navigation.as_mut().ok_or_else(invalid)?;
                writeln!(out, "{}", nav.travel(id, width, action))?;
            }
            ["fetch", id, width] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 160, 2048)? as u16;
                let url = workspace
                    .navigation
                    .as_mut()
                    .ok_or_else(invalid)?
                    .begin(id)?;
                workspace.start(id, width, Input::Loopback(url))?;
            }
            ["size", id, width] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 160, 2048)? as u16;
                if let Some(panel) = workspace.panels.iter().find(|p| p.id == id) {
                    if let Some(nav) = &mut workspace.navigation {
                        nav.clear(id);
                    }
                    panel.resize(width);
                }
            }
            ["close", id] => {
                let id = number(id, 1, i64::MAX as u64)?;
                if let Some(index) = workspace.panels.iter().position(|p| p.id == id) {
                    let panel = workspace.panels.remove(index).unwrap();
                    workspace.remove(panel);
                }
            }
            _ => return Err(invalid()),
        }
        out.flush()?;
    }
}

pub fn run(parent: &[u8], network: bool) -> io::Result<()> {
    extern "C" {
        fn signal(number: i32, handler: usize) -> usize;
    }
    // An interrupted UI can close its end during a reply. Translate SIGPIPE
    // into an I/O error so the child guards still run on this exit path.
    if unsafe { signal(13, 1) } == usize::MAX {
        return Err(io::Error::last_os_error());
    }
    if unsafe { getppid() }.to_string().as_bytes() != parent {
        return Err(invalid());
    }
    // Both ends of the UI socket are CLOEXEC in Photon. EOF on normal quit
    // or a crash drops Workspace and reaps all children before we exit.
    handle(io::stdin().lock(), io::stdout().lock(), network)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strict_commands_and_page_lengths() {
        let mut reply = Vec::new();
        // One embedded NUL makes the single document fail. Neither its
        // newlines nor its command-like content may affect the next poll.
        handle(
            &b"hello\nstart 7 0 7 600\n\0poll\nXsize 7 400\npoll\npoll\n"[..],
            &mut reply,
            false,
        )
        .unwrap();
        assert_eq!(reply, b"READY\n7 400 E1\n-\n");
        for bad in [
            "hello",
            "poll stray\n",
            "start 1 0 65537 800\n",
            "start 1 0 3 800\nxy",
            "start 1 2 0 800\n",
            "size 123 159\n",
            "size 4 2049\n",
            "close 01\n",
            "close 0\n",
            "fetch 1 640\n",
        ] {
            assert!(handle(bad.as_bytes(), io::sink(), false).is_err(), "{bad}");
        }
    }

    #[test]
    fn only_launch_can_select_a_loopback_address() {
        let url = b"http://127.0.0.1:8123/first?query";
        let mut setup = (url.len() as u16).to_be_bytes().to_vec();
        setup.extend_from_slice(url);
        let mut ready = Vec::new();
        let mut stream = setup.clone();
        stream.extend_from_slice(b"hello\npoll\n");
        handle(&stream[..], &mut ready, true).unwrap();
        assert_eq!(ready, b"READY\n-\n");
        for malformed in [
            "forget\nfetch 2 900\n",
            "fetch 2 900 /other\n",
            "fetch 2 900 1\n",
            "fetch 0 900\n",
            "fetch 1 0\n",
        ] {
            let mut stream = setup.clone();
            stream.extend_from_slice(malformed.as_bytes());
            assert!(handle(&stream[..], io::sink(), true).is_err());
        }
        for prefix in [&setup[..setup.len() - 1], &[0, 0], &[8, 1], &[0, 1, b'x']] {
            assert!(handle(prefix, io::sink(), true).is_err());
        }
    }

    #[test]
    fn stale_frames_and_closed_generations_disappear_immediately() {
        let first = Panel::new(1, 800);
        let second = Panel::new(2, 400);
        first.slot.lock().unwrap().state = State::Ready(b"old\n".to_vec(), Bindings::default());
        first.resize(600);
        first.resize(480);
        second.slot.lock().unwrap().state = State::Ready(b"L1\n".to_vec(), Bindings::default());
        let mut workspace = Workspace::default();
        workspace.panels.extend([first, second]);
        let mut reply = Vec::new();
        workspace.poll(&mut reply).unwrap();
        let old = workspace.panels.pop_front().unwrap();
        assert_eq!(old.id, 1);
        assert_eq!(old.slot.lock().unwrap().width, 480);
        old.slot.lock().unwrap().state = State::Failed(Failure::Renderer);
        workspace.remove(old);
        workspace.poll(&mut reply).unwrap();
        assert_eq!(reply, b"2 400 L1\n-\n");
    }
}
