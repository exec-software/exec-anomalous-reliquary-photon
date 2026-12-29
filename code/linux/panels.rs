// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! The workspace UI talks only to the broker. Each live generation owns
//! one supervised worker thread, one requested width and at most one reply.
//! No poll, close or resize waits for a renderer to finish.

use super::{getppid, invalid, reserve_stdio, Renderer};
use std::collections::VecDeque;
use std::ffi::OsStr;
use std::io::{self, BufRead, Read, Write};
use std::net::Shutdown;
use std::os::fd::OwnedFd;
use std::os::unix::net::UnixStream;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

const LIMIT: usize = 15;
const FAILURE: &[u8] = b"E1\n";

pub fn enter(args: &[&OsStr]) -> io::Result<()> {
    if !(args.len() == 5 || (args.len() == 6 && args[4] == "--scripts")) {
        return Err(invalid());
    }
    reserve_stdio()?;
    let (ui, relay) = UnixStream::pair()?;
    let mut broker = Command::new("/proc/self/exe")
        .arg("--panel-broker")
        .arg(std::process::id().to_string())
        .env_clear()
        .current_dir("/")
        .stdin(Stdio::from(OwnedFd::from(relay.try_clone()?)))
        .stdout(Stdio::from(OwnedFd::from(relay)))
        .stderr(Stdio::null())
        .spawn()?;
    // Preserve the launcher's PID for GTK. The browser's channel constructor
    // restores CLOEXEC on 0 and 1 before the UI can launch any web process.
    let error = Command::new(args[0])
        .args(&args[1..4])
        .arg("--panel-host")
        .args(&args[4..])
        .env("PHOTON_PANEL_CHANNEL", "1")
        .stdin(Stdio::from(OwnedFd::from(ui.try_clone()?)))
        .stdout(Stdio::from(OwnedFd::from(ui)))
        .exec();
    let _ = broker.kill();
    let _ = broker.wait();
    Err(error)
}

enum State {
    Pending,
    Idle,
    Ready(Vec<u8>),
    Failed,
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
}

fn render(slot: &Mutex<Slot>, scripts: &str, source: &[u8]) -> io::Result<()> {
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
        let line = renderer.frame(format!("{width}\n").as_bytes(), start)?;
        if !line.starts_with(b"P1|") && line != b"L1\n" {
            return Err(invalid());
        }
        let mut current = slot.lock().unwrap();
        if matches!(current.state, State::Closed) {
            return Ok(());
        }
        if current.width == width {
            current.state = State::Ready(line);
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
        }
    }

    fn start(&mut self, scripts: bool, source: Vec<u8>) {
        let shared = self.slot.clone();
        self.task = thread::Builder::new()
            .spawn(move || {
                let flag = if scripts { "1" } else { "0" };
                if render(&shared, flag, &source).is_err() {
                    shared.lock().unwrap().state = State::Failed;
                }
            })
            .ok();
        if self.task.is_none() {
            self.slot.lock().unwrap().state = State::Failed;
        }
    }

    fn resize(&self, width: u16) {
        let mut current = self.slot.lock().unwrap();
        current.width = width;
        if !matches!(current.state, State::Failed) {
            current.state = State::Pending;
            if let Some(task) = &self.task {
                task.thread().unpark();
            }
        }
    }

    fn close(self) -> Option<JoinHandle<()>> {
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
    panels: VecDeque<Panel>,
    retiring: Vec<JoinHandle<()>>,
}

impl Workspace {
    fn start(&mut self, id: u64, width: u16, scripts: bool, source: Vec<u8>) -> io::Result<()> {
        // Keep capacity failures local too. Bound the queue for rejected
        // requests in case the trusted UI stops consuming its responses.
        if self.panels.len() >= 2 * LIMIT || self.panels.iter().any(|p| p.id == id) {
            return Err(invalid());
        }
        let mut panel = Panel::new(id, width);
        if self.panels.iter().filter(|p| p.task.is_some()).count() >= LIMIT
            || self.retiring.len() >= LIMIT
            || source.contains(&0)
        {
            panel.slot.lock().unwrap().state = State::Failed;
        } else {
            panel.start(scripts, source);
        }
        self.panels.push_back(panel);
        Ok(())
    }

    fn remove(&mut self, panel: Panel) {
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
                    State::Ready(_) | State::Failed => {
                        std::mem::replace(&mut slot.state, State::Idle)
                    }
                    _ => State::Idle,
                };
                (slot.width, outcome)
            };
            let id = panel.id;
            match state {
                State::Ready(frame) => {
                    self.panels.push_back(panel);
                    write!(out, "{id} {width} ")?;
                    return out.write_all(&frame);
                }
                State::Failed => {
                    self.remove(panel);
                    write!(out, "{id} {width} ")?;
                    return out.write_all(FAILURE);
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

fn handle(mut input: impl BufRead, mut out: impl Write) -> io::Result<()> {
    let mut workspace = Workspace::default();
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
                let mut source = vec![0; len + 1];
                input.read_exact(&mut source[..len])?;
                source[len] = b'\n';
                workspace.start(id, width, *scripts == "1", source)?;
            }
            ["size", id, width] => {
                let id = number(id, 1, i64::MAX as u64)?;
                let width = number(width, 160, 2048)? as u16;
                if let Some(panel) = workspace.panels.iter().find(|p| p.id == id) {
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

pub fn run(parent: &[u8]) -> io::Result<()> {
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
    handle(io::stdin().lock(), io::stdout().lock())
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
        ] {
            assert!(handle(bad.as_bytes(), io::sink()).is_err(), "{bad}");
        }
    }

    #[test]
    fn stale_frames_and_closed_generations_disappear_immediately() {
        let first = Panel::new(1, 800);
        let second = Panel::new(2, 400);
        first.slot.lock().unwrap().state = State::Ready(b"old\n".to_vec());
        first.resize(600);
        first.resize(480);
        second.slot.lock().unwrap().state = State::Ready(b"L1\n".to_vec());
        let mut workspace = Workspace::default();
        workspace.panels.extend([first, second]);
        let mut reply = Vec::new();
        workspace.poll(&mut reply).unwrap();
        let old = workspace.panels.pop_front().unwrap();
        assert_eq!(old.id, 1);
        assert_eq!(old.slot.lock().unwrap().width, 480);
        old.slot.lock().unwrap().state = State::Failed;
        workspace.remove(old);
        workspace.poll(&mut reply).unwrap();
        assert_eq!(reply, b"2 400 L1\n-\n");
    }
}
