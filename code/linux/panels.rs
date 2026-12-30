// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! The workspace UI talks only to the broker. Each live generation owns
//! one supervised worker thread, one requested width and at most one reply.
//! No poll, press, close or resize waits for a renderer to finish.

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
        let mode = match base.as_deref() {
            Some(url) => Mode::Network(url),
            None if scripts => Mode::Scripted { revision: 0 },
            None => Mode::File,
        };
        render(slot, mode, &bytes).map_err(|_| Failure::Renderer)
    }
}

// The shell checks the table against the decoded text runs. Only the
// first run of each group can select a button in the worker.
struct Buttons {
    revision: u16,
    targets: Vec<u16>,
}

impl Buttons {
    fn decode(line: &[u8], previous: u16) -> io::Result<Self> {
        let mut input = line.strip_prefix(b"B1|").ok_or_else(invalid)?;
        let mut field = |min, max| {
            let end = input
                .iter()
                .take(6)
                .position(|&b| b == b'|')
                .ok_or_else(invalid)?;
            let raw = std::str::from_utf8(&input[..end]).map_err(|_| invalid())?;
            input = &input[end + 1..];
            number(raw, min, max).map(|n| n as u16)
        };
        let revision = field(u64::from(previous) + 1, u16::MAX.into())?;
        let count = field(1, 256)?;
        let mut targets = Vec::new();
        let mut last = None;
        for _ in 0..count {
            let op = field(0, 4095)?;
            let first = field(0, 4095)?;
            if matches!(last, Some(prior) if op <= prior) {
                return Err(invalid());
            }
            if first == op {
                targets.push(op);
            } else if targets.last() != Some(&first) {
                return Err(invalid());
            }
            last = Some(op);
        }
        if !input.starts_with(b"P1|") {
            return Err(invalid());
        }
        Ok(Self { revision, targets })
    }
}

enum Mode<'a> {
    File,
    Scripted { revision: u16 },
    Network(&'a str),
}

impl Mode<'_> {
    fn layout(&self, width: u16) -> String {
        let prefix = match self {
            Self::File => "",
            Self::Scripted { .. } => "events ",
            Self::Network(_) => "links ",
        };
        format!("{prefix}{width}\n")
    }

    fn decode(&mut self, line: Vec<u8>) -> io::Result<State> {
        if let Self::Network(url) = self {
            let (bindings, line) = Bindings::decode(url, line)?;
            return Ok(State::Ready(line, bindings, None));
        }
        let buttons = if line.starts_with(b"P1|") || line == b"L1\n" {
            None
        } else if let Self::Scripted { revision } = self {
            let buttons = Buttons::decode(&line, *revision)?;
            *revision = buttons.revision;
            Some(buttons)
        } else {
            return Err(invalid());
        };
        Ok(State::Ready(line, Bindings::default(), buttons))
    }
}

enum State {
    Pending,
    Idle,
    Ready(Vec<u8>, Bindings, Option<Buttons>),
    Published(Buttons),
    Pressed { width: u16, revision: u16, op: u16 },
    Failed(Failure),
    Closed,
}

struct Slot {
    width: u16,
    state: State,
    interrupt: Option<UnixStream>,
}

impl Slot {
    fn request(&mut self, mode: &Mode<'_>) -> Option<(u16, String)> {
        let (width, command) = match self.state {
            State::Pending => (self.width, mode.layout(self.width)),
            State::Pressed {
                width,
                revision,
                op,
            } => (width, format!("click {width} {revision} {op}\n")),
            _ => return None,
        };
        // A resize cannot drop an accepted click. Dispatch against its
        // original frame once, then reflow the changed DOM if necessary.
        self.state = if width == self.width {
            State::Idle
        } else {
            State::Pending
        };
        Some((width, command))
    }

    fn poll(&mut self) -> State {
        let next = match &mut self.state {
            State::Ready(_, _, buttons) => buttons.take().map_or(State::Idle, State::Published),
            State::Failed(_) => State::Idle,
            _ => return State::Idle,
        };
        std::mem::replace(&mut self.state, next)
    }
}

struct Panel {
    id: u64,
    slot: Arc<Mutex<Slot>>,
    task: Option<JoinHandle<()>>,
    cancelled: Arc<AtomicBool>,
}

fn render(slot: &Mutex<Slot>, mut mode: Mode<'_>, source: &[u8]) -> io::Result<()> {
    let mut start = Instant::now();
    let scripts = if matches!(mode, Mode::Scripted { .. }) {
        "1"
    } else {
        "0"
    };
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
        let (width, command) = {
            let mut current = slot.lock().unwrap();
            if matches!(current.state, State::Closed) {
                return Ok(());
            }
            match current.request(&mode) {
                Some(request) => request,
                None => {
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
        let frame = mode.decode(renderer.frame(command.as_bytes(), start)?)?;
        let mut current = slot.lock().unwrap();
        if matches!(current.state, State::Closed) {
            return Ok(());
        }
        if current.width == width {
            current.state = frame;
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
        if !matches!(
            current.state,
            State::Failed(_) | State::Closed | State::Pressed { .. }
        ) {
            current.state = State::Pending;
            if let Some(task) = &self.task {
                task.thread().unpark();
            }
        }
    }

    fn press(&self, width: u16, revision: u16, op: u16) -> bool {
        let mut current = self.slot.lock().unwrap();
        let State::Published(buttons) = &current.state else {
            return false;
        };
        if current.width != width || buttons.revision != revision || !buttons.targets.contains(&op)
        {
            return false;
        }
        current.state = State::Pressed {
            width,
            revision,
            op,
        };
        if let Some(task) = &self.task {
            task.thread().unpark();
        }
        true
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

    fn press(&self, id: u64, width: u16, revision: u16, op: u16) -> bool {
        self.panels
            .iter()
            .any(|panel| panel.id == id && panel.press(width, revision, op))
    }

    fn poll(&mut self, out: &mut impl Write) -> io::Result<()> {
        // Rotate on every completed response to keep a resizing panel from
        // starving its neighbours. No slot lock is held during output.
        for _ in 0..self.panels.len() {
            let panel = self.panels.pop_front().unwrap();
            let (width, state) = {
                let mut slot = panel.slot.lock().unwrap();
                (slot.width, slot.poll())
            };
            let id = panel.id;
            match state {
                State::Ready(frame, bindings, _) => {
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
            ["press", id, width, revision, op] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 160, 2048)? as u16;
                let revision = number(revision, 1, u16::MAX.into())? as u16;
                let op = number(op, 0, 4095)? as u16;
                let accepted = workspace.press(id, width, revision, op);
                out.write_all(if accepted { b"OK\n" } else { b"-\n" })?;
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
            "press 1 640 0 0\n",
            "press 1 640 65536 0\n",
            "press 1 640 1 4096\n",
            "press 1 640 1 00\n",
            "press 1 640 1 0 extra\n",
        ] {
            assert!(handle(bad.as_bytes(), io::sink(), false).is_err(), "{bad}");
        }
    }

    const BUTTONS: &[u8] = b"B1|7|3|0|0|2|0|4|4|P1|paint\n";

    #[test]
    fn only_scripted_layouts_can_publish_button_groups() {
        let mut network = Mode::Network("http://127.0.0.1:8123/");
        let mut scripts = Mode::Scripted { revision: 0 };
        assert_eq!(Mode::File.layout(320), "320\n");
        assert_eq!(network.layout(320), "links 320\n");
        assert_eq!(scripts.layout(320), "events 320\n");
        assert!(Mode::File.decode(BUTTONS.to_vec()).is_err());
        assert!(network.decode(BUTTONS.to_vec()).is_err());
        assert!(scripts.decode(b"A1|1|0|1|/|P1|paint\n".to_vec()).is_err());
        for plain in [&b"P1|paint\n"[..], b"L1\n"] {
            assert!(matches!(
                scripts.decode(plain.to_vec()),
                Ok(State::Ready(_, _, None))
            ));
        }
        assert!(scripts.decode(BUTTONS.to_vec()).is_ok());
        assert!(scripts.decode(BUTTONS.to_vec()).is_err());
        assert!(scripts.decode(b"B1|6|1|0|0|P1|paint\n".to_vec()).is_err());
        assert!(scripts
            .decode(b"B1|65535|1|4095|4095|P1|paint\n".to_vec())
            .is_ok());
    }

    #[test]
    fn reject_ambiguous_or_oversized_button_tables() {
        for fields in [
            "0|1|0|0|",
            "65536|1|0|0|",
            "01|1|0|0|",
            "1|0|",
            "1|257|",
            "1|1|0|",
            "1|1|0|+0|",
            "1|1|00|0|",
            "1|1|4096|4096|",
            "1|1|1|0|",
            "1|2|1|1|1|1|",
            "1|2|1|1|0|0|",
            "1|3|1|1|2|2|3|1|",
            "1|2|0|0|3|1|",
            "1|1|0|0|D1|",
            "1|1|0|0|1|1|",
        ] {
            let frame = format!("B1|{fields}P1|paint\n");
            assert!(Buttons::decode(frame.as_bytes(), 0).is_err(), "{fields}");
        }
    }

    #[test]
    fn one_press_per_published_revision_survives_queued_resize() {
        let mut workspace = Workspace::default();
        let mut mode = Mode::Scripted { revision: 0 };
        let panel = Panel::new(9, 640);
        let slot = panel.slot.clone();
        slot.lock().unwrap().state = mode.decode(BUTTONS.to_vec()).unwrap();
        workspace.panels.push_back(panel);
        assert!(!workspace.press(9, 640, 7, 0)); // Frame still in transit.
        let mut frame = Vec::new();
        workspace.poll(&mut frame).unwrap();
        assert_eq!(frame, [&b"9 640 "[..], BUTTONS].concat());
        assert!(!workspace.press(8, 640, 7, 0));
        assert!(!workspace.press(9, 320, 7, 0));
        assert!(!workspace.press(9, 640, 6, 0));
        assert!(!workspace.press(9, 640, 7, 2)); // Member, not a group head.
        assert!(!workspace.press(9, 640, 7, 3));
        assert!(workspace.press(9, 640, 7, 4));
        assert!(!workspace.press(9, 640, 7, 0));
        workspace.panels[0].resize(480);
        workspace.panels[0].resize(320);
        workspace.poll(&mut io::sink()).unwrap();
        let mut current = slot.lock().unwrap();
        assert_eq!(
            current.request(&mode),
            Some((640, "click 640 7 4\n".into()))
        );
        assert_eq!(current.request(&mode), Some((320, "events 320\n".into())));
        assert_eq!(current.request(&mode), None);
        current.state = mode.decode(b"B1|9|1|0|0|P1|paint\n".to_vec()).unwrap();
        drop(current);
        workspace.poll(&mut io::sink()).unwrap();
        assert!(!workspace.press(9, 320, 7, 0));
        workspace.panels[0].resize(480);
        assert!(!workspace.press(9, 480, 9, 0));
        assert!(!workspace.press(9, 320, 9, 0));
    }

    #[test]
    fn failed_and_closed_workers_revoke_activation() {
        let mut reply = Vec::new();
        handle(&b"hello\npress 9 640 7 0\npoll\n"[..], &mut reply, false).unwrap();
        assert_eq!(reply, b"READY\n-\n-\n");
        let panel = Panel::new(9, 640);
        let slot = panel.slot.clone();
        slot.lock().unwrap().state = State::Failed(Failure::Renderer);
        assert!(!panel.press(640, 7, 0));
        slot.lock().unwrap().state = State::Published(Buttons::decode(BUTTONS, 0).unwrap());
        assert!(panel.press(640, 7, 0));
        panel.close();
        assert!(slot
            .lock()
            .unwrap()
            .request(&Mode::Scripted { revision: 7 })
            .is_none());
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
        first.slot.lock().unwrap().state =
            State::Ready(b"old\n".to_vec(), Bindings::default(), None);
        first.resize(600);
        first.resize(480);
        second.slot.lock().unwrap().state =
            State::Ready(b"L1\n".to_vec(), Bindings::default(), None);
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
