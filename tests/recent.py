# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise Recently closed with real keyboard events on a private desktop."""

from http.server import ThreadingHTTPServer
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading

from browser import ROOT, on_display, routes, xdo
from reopen import Site


def exercise(edition, command, server, confirm):
    origin = f"http://127.0.0.1:{server.server_port}"
    settle = 1.4 if edition == "VM" else 0.6
    args = [*command, *(["--confirm"] if confirm else []), origin + "/anchor"]
    edition += " --confirm" if confirm else " default"

    def quiet(action, timeout=settle):
        try:
            event = server.events.get(timeout=timeout)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected {event} after {action}")

    def keys(*chords):
        xdo("key", "--delay", "100", *chords)
        quiet(chords)

    def loaded(path):
        for expected in (path, "/ready" + path):
            try:
                event = server.events.get(timeout=20)
            except Empty:
                raise AssertionError(f"{edition} timed out waiting for {expected}") from None
            if event != expected:
                raise AssertionError(f"{edition} expected {expected}, got {event}")
        quiet(path, settle / 2)  # Let Photon consume the commit before closing the panel.

    def visit_and_close(path, shortcut="ctrl+t"):
        keys(shortcut)
        xdo("type", "--delay", "18", origin + path)
        xdo("key", "Return")
        loaded(path)
        keys("ctrl+w")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1", "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            loaded("/anchor")
            visit_and_close("/first")
            visit_and_close("/second")
            visit_and_close("/second")

            # Opening and browsing the list must not contact either page
            # or let desktop shortcuts reload the anchor behind the overlay.
            keys("ctrl+shift+h")
            keys("ctrl+r", "ctrl+shift+t")
            keys("Down")
            # Removing the middle row should focus its new neighbor at the
            # same position, not jump back to the newest /second.
            keys("Delete")
            xdo("key", "Return")
            loaded("/first")  # The older row, now consumed.
            keys("ctrl+w")

            # Closing /first again puts it above /second. Forget /first
            # and require the desktop shortcut to find exactly one row.
            keys("ctrl+shift+h")
            keys("Delete")
            keys("Escape")
            xdo("key", "ctrl+shift+t")
            loaded("/second")
            keys("ctrl+shift+t")
            keys("ctrl+w")

            # Closing the second workspace must remove its newest row
            # and keep the original workspace's /second available.
            visit_and_close("/first", "ctrl+n")
            keys("ctrl+shift+w")
            keys("Tab", "Return")
            xdo("key", "ctrl+shift+t")
            loaded("/second")
            keys("ctrl+w")

            # Clear two rows. Reloading the original anchor proves the
            # empty-list shortcut was handled back on the live desktop.
            visit_and_close("/first")
            keys("ctrl+shift+h")
            keys("Tab", "Tab", "Tab", "Return")
            keys("Escape")
            keys("ctrl+shift+t")
            xdo("key", "ctrl+r")
            loaded("/anchor")
            xdo("key", "ctrl+q")
            if app.wait(timeout=15) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print(f"Photon {edition} Recently closed review, selection, removal and clearing passed", flush=True)


def run_in_xvfb():
    for edition, command in routes():
        for confirm in (False, True):
            with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
                server.events = Queue()
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    exercise(edition, command, server, confirm)
                finally:
                    server.shutdown()
                    thread.join()


if __name__ == "__main__":
    on_display("recent")
