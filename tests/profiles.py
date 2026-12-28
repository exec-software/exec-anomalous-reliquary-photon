# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise website profiles on a private X display and one loopback origin."""

from contextlib import contextmanager
from http.cookies import SimpleCookie
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading

from browser import Fixture, on_display, routes, xdo


class Preferences(Fixture):
    # Use the same site and the same keys throughout. Check cookies on real
    # HTTP requests and localStorage from an independently loaded document.
    def do_GET(self):
        cookies = SimpleCookie(self.headers.get("Cookie", ""))
        palette = cookies["palette"].value if "palette" in cookies else "empty"
        self.server.events.put((self.path, palette, "compact" in cookies))
        if self.path not in ("/plum", "/blue", "/sand", "/read"):
            self.reply(None)
            return
        page = b"""<!doctype html><link rel="icon" href="data:,"><script>
            const read = () => localStorage.getItem('palette') || 'empty';
            const before = read();
            const choice = location.pathname.slice(1);
            if (choice !== 'read') localStorage.setItem('palette', choice);
            fetch('/observed/' + before + '/' + read());
        </script>"""
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(page)))
        if self.path != "/read":
            self.send_header("Set-Cookie", f"palette={self.path[1:]}; Max-Age=86400; Path=/; HttpOnly")
            self.send_header("Set-Cookie", "compact=yes; Path=/; HttpOnly")
        self.end_headers()
        self.wfile.write(page)


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    home = Path.home() / edition
    home.mkdir(mode=0o700)
    profiles = home / "data/org.anomalous.photon/profiles"
    checkpoint = profiles / "Alpha/recovery/session.photon"
    env = dict(os.environ, HOME=str(home), XDG_STATE_HOME=str(home / "state"),
               XDG_CONFIG_HOME=str(home / "config"), XDG_DATA_HOME=str(home / "data"),
               XDG_CACHE_HOME=str(home / "cache"))

    def quiet(seconds=0.7):
        try:
            event = server.events.get(timeout=seconds)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {event}")

    @contextmanager
    def launch(*args, direct=False):
        with tempfile.TemporaryFile() as log, subprocess.Popen(
                [*command, *args], cwd=home, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
            try:
                window = xdo("search", "--sync", "--all", "--onlyvisible", "--limit", "1",
                             "--pid", str(app.pid), "--name", "^Photon")
                xdo("windowfocus", "--sync", window)
                if not direct:
                    quiet()  # Neither the picker nor the recovery review should visit a site.
                yield window
                xdo("key", "ctrl+q")
                if app.wait(timeout=20) != 0:
                    raise AssertionError(f"{edition} exited with {app.returncode}")
                quiet(0.2)
            except BaseException:
                if app.poll() is None:
                    app.kill()
                    app.wait()
                log.seek(0)
                sys.stderr.write(log.read().decode(errors="replace"))
                raise

    def refused(*args):
        attempt = subprocess.run([*command, *args], cwd=home, env=env, capture_output=True, timeout=20)
        if attempt.returncode <= 0:
            raise AssertionError(f"{edition} expected a checked refusal for {args}")
        quiet(0.2)

    def observe(path="/read", before="empty", session=False):
        after = before if path == "/read" else path[1:]
        for expected in [(path, before, session),
                         (f"/observed/{before}/{after}", after, session or path != "/read")]:
            try:
                actual = server.events.get(timeout=20)
            except Empty:
                raise AssertionError(f"{edition} timed out waiting for {expected}") from None
            if actual != expected:
                raise AssertionError(f"{edition} expected {expected}, got {actual}")

    def visit(path, before="empty", session=False):
        xdo("key", "ctrl+l", "sleep", "0.55", "type", "--delay", "12", origin + path)
        xdo("key", "Return")
        observe(path, before, session)

    def create(name):
        quiet()
        xdo("type", "--delay", "25", name)
        xdo("key", "Return")
        quiet()

    def confirm():
        # Cancel or Not now has initial focus on each review.
        xdo("key", "Tab", "sleep", "0.2", "key", "Return")

    def review_removal():
        confirm()  # Alpha's Manage button opens the first review.
        quiet()
        # Tab past Clear site data to the separate Remove profile action.
        xdo("key", "Tab", "Tab", "sleep", "0.2", "key", "Return")
        quiet()

    refused("--profile")
    refused("--profile", "Missing", origin + "/read")
    with launch() as window:
        xdo("windowfocus", "--sync", window, "key", "ctrl+alt+p", "sleep", "0.7", "key", "Return")
        create("Alpha")
        refused("--profile", "Alpha", origin + "/read")
        xdo("windowfocus", "--sync", window)
        visit("/plum")
        # Another panel must see the same in-process site state.
        xdo("key", "ctrl+t", "sleep", "0.7")
        visit("/read", "plum", True)
        # Keep just the read-only page for the recovery check. Revisiting
        # the writer after clearing would immediately set new preferences.
        xdo("key", "ctrl+w", "sleep", "0.7")
        visit("/read", "plum", True)
        xdo("key", "ctrl+alt+r")
        quiet()
        confirm()
        quiet()
    saved = checkpoint.read_bytes()
    panels = json.loads(saved)["desks"][0]["panels"]
    if [p["url"] for p in panels] != [origin + "/read"]:
        raise AssertionError(f"{edition} wrong profile recovery addresses")

    # Alpha is valid and unlocked. Only the conflicting options should fail.
    refused("--temporary", "--profile", "Alpha", origin + "/read")
    refused("--profile", "Alpha", "--temporary", origin + "/read")
    with launch():
        # Move past Alpha and its Manage action to the Temporary row.
        xdo("key", "Tab", "Tab", "Return")
        quiet()
        visit("/read")
    with launch():
        xdo("key", "ctrl+n")
        create("Beta")
        visit("/blue")
    with launch("--temporary"):
        visit("/sand")
    # An unqualified URL should skip the picker and all named profiles.
    with launch(origin + "/read", direct=True):
        observe()

    with launch():
        # First name, then its Manage action. Cancelling must
        # preserve the named profile and leave the first name focused.
        confirm()
        quiet()
        xdo("key", "Escape", "sleep", "0.5", "key", "Return")
        quiet()
        xdo("key", "Escape")  # Decline Alpha's recovery review.
        quiet()
        visit("/read", "plum")
    with launch("--profile", "Beta", "--confirm", origin + "/read", direct=True):
        observe(before="blue")

    with launch():
        confirm()
        quiet()
        confirm()
        quiet()
    if checkpoint.read_bytes() != saved:
        raise AssertionError(f"{edition} clearing website data changed the separate recovery copy")
    with launch("--profile", "Alpha"):
        confirm()  # Explicitly continue the saved session after clearing.
        observe()
        visit("/sand")

    before_removal = checkpoint.read_bytes()
    with launch() as window:
        review_removal()
        # The name must stay bound to the reviewed profile through the
        # second decision, even if another window tries to claim it.
        refused("--profile", "Alpha", origin + "/read")
        xdo("windowfocus", "--sync", window)
        xdo("key", "Escape")
        quiet()
    if checkpoint.read_bytes() != before_removal:
        raise AssertionError(f"{edition} cancelling removal changed Alpha's recovery copy")
    with launch("--profile", "Alpha", origin + "/read", direct=True):
        observe(before="sand")

    with launch():
        review_removal()
        confirm()  # Only this second review may remove the whole profile.
        quiet()
    if os.path.lexists(profiles / "Alpha"):
        raise AssertionError(f"{edition} Alpha's profile directory survived removal")
    refused("--profile", "Alpha", origin + "/read")
    with launch("--profile", "Beta", origin + "/read", direct=True):
        observe(before="blue")
    print(f"Photon {edition} profile persistence, isolation, locking, clearing and removal passed", flush=True)


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Preferences) as server:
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
    on_display("profiles")
