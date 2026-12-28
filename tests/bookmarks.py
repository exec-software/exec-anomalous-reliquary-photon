# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Use real GTK shortcuts and a loopback site to check profile bookmarks."""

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

from browser import Fixture, on_display, routes, xdo


PAPER = "/paper?beam=green#figure-2"


class Library(Fixture):
    def do_GET(self):
        self.server.events.put(self.path)
        if self.path == "/start":
            self.send_response(302)
            self.send_header("Location", PAPER)
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/mutable":
            self.reply(b"""<script>
              document.addEventListener('visibilitychange', () => {
                if (document.hidden && location.pathname === '/mutable') {
                  history.replaceState(null, '', '/changed');
                  fetch('/address-changed');
                }
              });
            </script>""")
        elif self.path in (PAPER.split("#")[0], "/map"):
            # Confirm that the site owns keyboard focus before invoking a
            # shortcut. A bookmark name typed into this field fails the test.
            self.reply(b"""<input autocomplete="off" style="position:fixed;inset:0;width:100%;height:100%"
                onfocus="this.onfocus=null;fetch('/focused')"
                oninput="fetch('/unexpected-input')">""")
        else:
            self.reply(None)


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    home = Path.home() / edition
    home.mkdir(mode=0o700)
    profiles = home / "data/org.anomalous.photon/profiles"
    alpha = profiles / "Alpha/bookmarks.json"
    beta = profiles / "Beta/bookmarks.json"
    env = dict(os.environ, HOME=str(home), XDG_STATE_HOME=str(home / "state"),
               XDG_CONFIG_HOME=str(home / "config"), XDG_DATA_HOME=str(home / "data"),
               XDG_CACHE_HOME=str(home / "cache"))

    def expect(path):
        try:
            actual = server.events.get(timeout=20)
        except Empty:
            raise AssertionError(f"{edition} timed out waiting for {path}") from None
        if actual != path:
            raise AssertionError(f"{edition} expected {path}, got {actual}")

    def quiet(seconds=0.6):
        try:
            event = server.events.get(timeout=seconds)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {event}")

    @contextmanager
    def launch(*args):
        with tempfile.TemporaryFile() as log, subprocess.Popen(
                [*command, *args], cwd=home, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
            try:
                window = xdo("search", "--sync", "--all", "--onlyvisible", "--limit", "1",
                             "--pid", str(app.pid), "--name", "^Photon")
                xdo("windowfocus", "--sync", window)
                quiet()  # Neither the picker nor loading a bookmark list should contact a site.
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

    def keys(*chords):
        xdo("key", "--delay", "100", *chords)
        quiet()

    def type_text(value):
        xdo("type", "--delay", "15", value)

    def loaded(path):
        expect(path.split("#")[0])
        expect("/ready" + path.split("?")[0])
        quiet(0.3)  # Let the host consume WebKit's completion event.

    def visit(path):
        keys("ctrl+l")
        type_text(origin + path)
        xdo("key", "Return")
        if path == "/start":
            expect(path)
            path = PAPER
        loaded(path)

    def edit(title, finish="Return"):
        keys("ctrl+d")
        type_text(title)  # Replace the preselected suggestion or existing title.
        keys(finish)

    def search(term):
        keys("ctrl+b")
        type_text(term)
        quiet(0.2)

    def check(file, *entries):
        actual = json.loads(file.read_bytes())["items"] if file.exists() else []
        expected = [{"title": title, "url": origin + path} for title, path in entries]
        if actual != expected:
            raise AssertionError(f"{edition} unexpected bookmarks in {file}: {actual}, expected {expected}")

    paper, atlas = ("Optics notes", PAPER), ("Atlas", "/map")
    with launch() as window:
        keys("ctrl+alt+p")
        keys("Return")
        type_text("Alpha")
        keys("Return")
        visit("/start")
        xdo("mousemove", "--window", window, "510", "340", "click", "1")
        expect("/focused")
        # Deliberately press Escape immediately after the last character.
        # A premature focus transfer can send pending input into the site.
        edit("Discard", "Escape")
        check(alpha)
        edit("First draft")
        check(alpha, ("First draft", PAPER))
        edit(paper[0])
        check(alpha, paper)  # A rename must keep the final URL and avoid a duplicate.
        visit("/map")
        edit(atlas[0])
        check(alpha, atlas, paper)

    with launch():
        keys("Tab", "Return")  # Manage Alpha.
        keys("Tab", "Return")  # Clear site data only.
    check(alpha, atlas, paper)

    with launch("--profile", "Alpha") as window:
        # Both filters must skip the first (newest) bookmark.
        search("beam=green")
        xdo("key", "Return")
        loaded(PAPER)
        visit("/map")
        xdo("mousemove", "--window", window, "510", "340", "click", "1")
        expect("/focused")
        search("OPTICS")
        xdo("key", "shift+Return")
        loaded(PAPER)
        keys("ctrl+w")
        xdo("key", "ctrl+r")
        loaded("/map")  # Closing the new panel revealed the original one.

        search("Atlas")
        keys("Down", "Delete")
        keys("Escape")
        check(alpha, atlas, paper)
        keys("Down", "Delete")
        keys("Tab", "Return")
        check(alpha, paper)
        keys("Escape")

    with launch():
        keys("ctrl+n")  # Create a second profile directly from the picker.
        type_text("Beta")
        keys("Return")
        search("Optics")
        keys("Return")  # No match in the other profile.
        keys("Escape")
        visit("/map")
        edit("Beta map")
        visit("/mutable")
        xdo("key", "ctrl+d")
        expect("/address-changed")
        quiet()
        type_text("Frozen")
        keys("Return")
        check(beta, ("Frozen", "/mutable"), ("Beta map", "/map"))
        search("Frozen")
        keys("Down", "Delete")
        keys("Tab", "Return")
        keys("Escape")
    check(beta, ("Beta map", "/map"))
    check(alpha, paper)

    with launch("--temporary"):
        search("Optics")
        keys("Return")
        keys("Escape")
        visit("/map")
        edit("Transient")
        keys("ctrl+h")
        search("Transient")
        xdo("key", "Return")
        loaded("/map")
    with launch("--temporary"):
        search("Transient")
        keys("Return")  # Temporary bookmarks did not survive the process.
        keys("Escape")
    check(alpha, paper)
    check(beta, ("Beta map", "/map"))

    with launch():
        keys("Tab", "Return")  # Manage Alpha.
        keys("Tab", "Tab", "Return")  # Separate removal review.
        keys("Tab", "Return")
    if os.path.lexists(alpha.parent):
        raise AssertionError(f"{edition} the removed profile still exists")
    check(beta, ("Beta map", "/map"))
    # A refused shortcut still takes focus away from an untrusted input.
    # An invalid store must not be replaced or prevent ordinary browsing.
    beta.write_bytes(b"bad bookmark format")
    with launch("--profile", "Beta") as window:
        visit("/map")
        xdo("mousemove", "--window", window, "510", "340", "click", "1")
        expect("/focused")
        search("Private filter")
        keys("Escape")
    if beta.read_bytes() != b"bad bookmark format":
        raise AssertionError(f"{edition} replaced a damaged bookmark file")
    print(f"Photon {edition} bookmark editing, search, panels and profile isolation passed", flush=True)


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Library) as server:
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
    on_display("bookmarks")
