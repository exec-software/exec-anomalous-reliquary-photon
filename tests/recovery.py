# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise opt-in session recovery across normal and interrupted Linux launches."""

from contextlib import contextmanager
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time

from browser import Fixture, PAGES, on_display, routes, xdo


# This click changes the committed URL without a new page load. A checkpoint
# that only follows address submissions or workspace changes will miss it.
PAGES["/checkpoint"] = b"""<script>
addEventListener('click', () => {
    history.replaceState(null, '', '/crash');
    fetch('/advanced');
}, {once:true});
</script>"""
PAGES["/crash"] = b"Recovered after interruption"


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    home = Path.home() / edition
    home.mkdir(mode=0o700)
    state = home / "state"
    checkpoint = state / "photon/session.photon"
    env = dict(os.environ, HOME=str(home), XDG_STATE_HOME=str(state),
               XDG_CONFIG_HOME=str(home / "config"), XDG_DATA_HOME=str(home / "data"),
               XDG_CACHE_HOME=str(home / "cache"))

    def expect(*events):
        for expected in events:
            try:
                actual = server.events.get(timeout=20)
            except Empty:
                raise AssertionError(f"{edition} timed out waiting for {expected}") from None
            if actual != expected:
                raise AssertionError(f"{edition} expected {expected}, got {actual}")

    def quiet(seconds=0.8):
        try:
            actual = server.events.get(timeout=seconds)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected network request {actual}")

    @contextmanager
    def launch(path="", *, interrupt=False, confirm_mode=False):
        args = list(command)
        if confirm_mode:
            args.append("--confirm")
        if path:
            args.append(origin + path)
        with tempfile.TemporaryFile() as log, subprocess.Popen(
                args, cwd=home, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
            try:
                window = xdo("search", "--sync", "--all", "--onlyvisible", "--limit", "1",
                             "--pid", str(app.pid), "--name", "^Photon$")
                xdo("windowfocus", "--sync", window)
                if path:
                    expect(path, "/ready" + path)
                quiet()  # A startup review cannot contact any saved site.
                yield window
                if interrupt:
                    app.kill()
                else:
                    xdo("key", "ctrl+q")
                if app.wait(timeout=15) != (-9 if interrupt else 0):
                    raise AssertionError(f"{edition} exited with {app.returncode}")
                quiet(0.2)
            except BaseException:
                if app.poll() is None:
                    app.kill()
                    app.wait()
                log.seek(0)
                sys.stderr.write(log.read().decode(errors="replace"))
                raise

    def visit(path):
        xdo("key", "ctrl+l", "sleep", "0.55", "type", "--delay", "14", origin + path)
        xdo("key", "Return")
        expect(path, "/ready" + path)

    def confirm():
        # The safe option starts focused in both settings and the review.
        xdo("key", "Tab", "sleep", "0.15", "key", "Return")

    def toggle():
        xdo("key", "ctrl+alt+r")
        quiet()
        confirm()

    def wait_for(path, stage=1):
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            if not path and not checkpoint.exists():
                return
            if path and checkpoint.is_file():
                data = checkpoint.read_bytes()
                saved = json.loads(data)
                desk = saved["desks"][0]
                if (saved["light"] and desk["stage"] == stage and saved["active"] == desk["id"]
                        and [p["url"] for p in desk["panels"]] == [origin + path]):
                    return data
            time.sleep(0.1)
        raise AssertionError(f"{edition} recovery copy did not reach {path or 'cleared'}")

    with launch() as window:
        visit("/checkpoint")
        xdo("mousemove", "--window", window, "1154", "46", "click", "1")
        quiet(2)
        if checkpoint.exists():
            raise AssertionError("Photon saved page addresses before opt-in")
        toggle()
        before = wait_for("/checkpoint", stage=0)
        for item, mode in ((checkpoint.parent, 0o700), (checkpoint, 0o600)):
            if item.is_symlink() or item.stat().st_mode & 0o777 != mode:
                raise AssertionError(f"{edition} expected private permissions on {item.name}")

        # A second normal launch must not review or save over the owner's copy.
        with launch():
            visit("/other")
            quiet(2)
        if checkpoint.read_bytes() != before:
            raise AssertionError("A competing window changed the saved session")
        # Quit directly behind Stage in the host queue, before the next timer.
        xdo("windowfocus", "--sync", window, "key", "ctrl+shift+f")

    original = wait_for("/checkpoint")
    with launch():
        # A menu command must not open a chooser, uncover the desktop or
        # load a saved site while the restart review is in front.
        xdo("key", "ctrl+n", "ctrl+s", "ctrl+o", "ctrl+alt+r")
        quiet()
    with launch():
        xdo("key", "Escape")
        quiet()
    with launch("/other"):
        pass
    with launch(confirm_mode=True):
        visit("/other")
    if checkpoint.read_bytes() != original:
        raise AssertionError("Dismissing recovery or launching a URL replaced the saved session")

    with launch(interrupt=True) as window:
        confirm()
        expect("/checkpoint", "/ready/checkpoint")
        # This point is outside the panel's normal rectangle and inside Stage.
        xdo("mousemove", "--window", window, "55", "360", "click", "1")
        expect("/advanced")
        crashed = wait_for("/crash")

    # A readable private file can still contain an invalid session. A
    # normal launch and quit must leave it for inspection, even after use.
    checkpoint.write_bytes(b'{"schema":"photon.session.v1"}')
    with launch():
        visit("/other")
    if checkpoint.read_bytes() != b'{"schema":"photon.session.v1"}':
        raise AssertionError("Invalid recovery data was overwritten")
    checkpoint.write_bytes(crashed)

    with launch():
        confirm()
        expect("/crash", "/ready/crash")
        toggle()
        wait_for("")
    with launch():
        visit("/other")
        quiet()
    if checkpoint.exists():
        raise AssertionError("Recovery resumed after being turned off")
    print(f"Photon {edition} opt-in, restart, crash recovery and clearing passed", flush=True)


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for edition, command in routes():
                exercise(edition, command, server)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("recovery")
