# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise WebKit attachment decisions through Photon's Linux UI."""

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

from browser import Fixture, on_display, routes, xdo


# Three full-height targets in the first panel. Only the original document
# can advance the counter across a POST and two visits to the Downloads list.
PAGE = b"""
<style>
button, a { position: fixed; top: 0; width: 33%; height: 100%; }
</style>
<form method="post" action="/export">
  <input type="hidden" name="sample" value="light">
  <button style="left:0">Export</button>
</form>
<button style="left:33%" onclick="fetch('/live/' + (++count))">Count</button>
<a style="right:0" href="/slow">Slow download</a>
<script>let count = 0;</script>
"""
PAYLOAD = bytes(range(256)) * 1024


class Site(Fixture):
    def attachment(self, *, slow=False):
        self.send_response(200)
        self.send_header("Content-Disposition", 'attachment; filename="light.bin"')
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(PAYLOAD) * (64 if slow else 1)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(PAYLOAD)
        if slow:
            # Keep the response incomplete until the test has witnessed
            # cleanup. A timeout or natural completion cannot pass for Cancel.
            if not self.server.release.wait(timeout=90):
                self.server.events.put("slow response timed out")

    def do_GET(self):
        self.server.events.put(self.path)
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/report.bin")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/report.bin":
            self.attachment()
        elif self.path == "/slow":
            self.attachment(slow=True)
        else:
            self.reply(PAGE if self.path == "/start" else None)

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode("ascii")
        self.server.events.put(f"POST {self.path} {body}")
        self.attachment()


def exercise(edition, command, server):
    home = Path.home() / edition
    home.mkdir(mode=0o700)
    defaults = home / "Downloads"
    chosen = home / "Chosen files"
    slow = home / "In progress"
    recovery = home / "state/photon"
    protected = recovery / "blocked.bin"
    for directory in (defaults, chosen, slow):
        directory.mkdir()
    env = dict(os.environ, HOME=str(home), XDG_STATE_HOME=str(home / "state"),
               XDG_CONFIG_HOME=str(home / "config"), XDG_DATA_HOME=str(home / "data"),
               XDG_CACHE_HOME=str(home / "cache"))
    origin = f"http://127.0.0.1:{server.server_port}"
    seen = []

    def expect(path):
        try:
            actual = server.events.get(timeout=20)
        except Empty:
            raise AssertionError(f"{edition} waiting for {path}, exit={app.poll()}, saw {seen}") from None
        seen.append(actual)
        if actual != path:
            raise AssertionError(f"{edition} expected {path}, saw {seen}")

    def quiet(seconds=0.45):
        try:
            actual = server.events.get(timeout=seconds)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {actual} after {seen}")

    def wait_for(test, label):
        deadline = time.monotonic() + 15
        while app.poll() is None and time.monotonic() < deadline:
            result = test()
            if result:
                return result
            time.sleep(0.08)
        raise AssertionError(f"{edition} waiting for {label}, exit={app.poll()}, saw {seen}")

    def window_named(name):
        result = subprocess.run(["xdotool", "search", "--onlyvisible", "--limit", "1",
                                 "--name", f"^{name}$"], text=True, capture_output=True, timeout=3)
        return result.stdout.strip()

    def keys(*chords):
        xdo("key", "--delay", "100", *chords)
        quiet(1.1 if "ctrl+j" in chords else 0.5)

    def click(x, request):
        xdo("mousemove", "--window", window, str(x), "385", "click", "1")
        expect(request)
        # The server sees the request before WebKit hands the response
        # to Photon. Let the transfer reach the toolbar before opening it.
        quiet(0.45 if request.startswith("/live/") else 1.4)

    def check_no_automatic_save():
        if window_named("Save download"):
            raise AssertionError(f"{edition} opened a save dialog without a Save as action")
        if any(defaults.iterdir()) or any(home.glob("*.bin")) or any(slow.iterdir()) or protected.exists():
            raise AssertionError(f"{edition} unexpected download files after {seen}")

    def chooser(path=None, *, session=False):
        title = "Save session with page addresses" if session else "Save download"
        xdo("key", "ctrl+s" if session else "Return")
        dialog = wait_for(lambda: window_named(title), title)
        xdo("windowfocus", "--sync", dialog, "sleep", "0.45")
        if path is None:
            xdo("key", "Escape")
        else:
            xdo("key", "ctrl+a", "type", "--delay", "8", str(path))
            xdo("key", "Return")
        wait_for(lambda: not window_named(title), "save dialog to close")
        xdo("windowfocus", "--sync", window)
        quiet()

    def start_slow():
        click(900, "/slow")
        check_no_automatic_save()
        keys("ctrl+j")
        target = slow / "slow.bin"
        chooser(target)
        wait_for(lambda: any(p.is_file() and p.stat().st_size for p in slow.rglob("*")),
                 "partial download data in the selected directory")
        if target.exists():
            raise AssertionError(f"{edition} published an incomplete file")
        keys("Escape")

    def check_address():
        # Use only the clipboard of the disposable X server.
        subprocess.run(["xsel", "--clipboard", "--clear"], check=True, timeout=3)

        def selected():
            # WebKit can settle the retained address after the first
            # selection. Reselect it on retry and allow GTK to move focus.
            xdo("key", "ctrl+l", "sleep", "0.25", "key", "ctrl+c")
            result = subprocess.run(["xsel", "--clipboard", "--output", "--selectionTimeout", "500"],
                                    text=True, capture_output=True, timeout=3)
            return result.returncode == 0 and result.stdout == origin + "/start"

        wait_for(selected, "the original address in the toolbar")

    def typed_download():
        check_address()
        xdo("type", "--delay", "12", origin + "/redirect")
        xdo("key", "Return")
        expect("/redirect")
        expect("/report.bin")
        quiet(1.4)
        check_no_automatic_save()
        check_address()
        click(560, "/live/2")
        # Take fresh copies while the attachment still awaits a decision.
        # Neither a transient redirect nor the attachment belongs to a desk.
        session = home / "Reading.photon"
        chooser(session, session=True)
        keys("ctrl+alt+r")
        keys("Tab", "Return")
        for path in (session, recovery / "session.photon"):
            wait_for(path.is_file, f"the session at {path}")
            document = json.loads(path.read_bytes())
            urls = [panel["url"] for desk in document["desks"] for panel in desk["panels"]]
            if urls != [origin + "/start"]:
                raise AssertionError(f"{edition} unexpected addresses in {path}: {urls}")
        keys("ctrl+j")
        chooser()  # The typed request survived the session and recovery checks.
        keys("Tab", "Return")
        check_no_automatic_save()
        keys("Escape")
        # An ignored decline would still present Save as on reopening.
        keys("ctrl+j")
        keys("Return")
        check_no_automatic_save()
        click(560, "/live/3")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=home, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = wait_for(lambda: window_named("Photon"), "Photon")
            xdo("windowfocus", "--sync", window)
            quiet(0.8)  # Start without a URL so opt-in recovery is available.
            keys("ctrl+l")
            xdo("type", "--delay", "12", origin + "/start")
            xdo("key", "Return")
            expect("/start")
            expect("/ready/start")
            quiet()
            click(560, "/live/1")
            typed_download()
            click(260, "POST /export sample=light")
            check_no_automatic_save()
            keys("ctrl+j")
            chooser()  # Cancel the chooser, leaving the original response pending.
            check_no_automatic_save()
            if any(chosen.iterdir()):
                raise AssertionError(f"{edition} saved before approval")
            keys("Escape")
            keys("ctrl+j")
            # Recovery created this folder on opt-in. Even an unused name
            # here must leave the same POST available for a safe retry.
            chooser(protected)
            check_no_automatic_save()
            keys("Escape")
            keys("ctrl+j")
            saved = chosen / "Selected sample.bin"
            chooser(saved)
            wait_for(saved.is_file, "completed POST download")
            keys("Escape")
            click(560, "/live/4")

            start_slow()
            keys("ctrl+j")
            keys("Return")  # Cancel is the first action on an active transfer.
            wait_for(lambda: not any(slow.iterdir()), "partial files to disappear on Cancel")
            keys("Escape")
            click(560, "/live/5")
            start_slow()
            keys("ctrl+w")
            wait_for(lambda: not any(slow.iterdir()), "partial files to disappear on panel close")
            check_no_automatic_save()
            xdo("key", "ctrl+q")
            if app.wait(timeout=15) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
            quiet()
            check_no_automatic_save()
            if list(chosen.iterdir()) != [saved] or saved.read_bytes() != PAYLOAD:
                raise AssertionError(f"{edition} expected one intact binary response at {saved}")
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print(f"Photon {edition} downloads passed", flush=True)


def run_in_xvfb():
    for edition, command in routes():
        with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
            server.events = Queue()
            server.release = threading.Event()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                exercise(edition, command, server)
            finally:
                server.release.set()
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    on_display("downloads")
