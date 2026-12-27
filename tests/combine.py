# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Opt-in live workspace import test. Run python3 -B tests/combine.py after building."""

import json
from http.server import ThreadingHTTPServer
from pathlib import Path
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time

from browser import ROOT, Fixture, PAGES, on_display, routes, xdo


# Only the original WebView can advance its own in-memory count.
PAGES["/current"] = PAGES["/chosen"] = b"""<script>
let count = 0;
document.onclick = () => fetch(location.pathname + '/' + (++count));
document.onvisibilitychange = () => {
    if (count) fetch(location.pathname + (document.hidden ? '/away' : '/shown'));
};
</script>"""
PAGES["/skipped"] = b"This address must never be requested"


def exercise(app, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    path = Path.home() / "Reading list.photon"
    seen = []

    def expect(*paths):
        # Visibility signals can arrive in either order on a workspace switch.
        pending = list(paths)
        while pending:
            try:
                actual = server.events.get(timeout=15)
            except Empty:
                raise AssertionError(f"Waiting for {pending}, exit={app.poll()}, saw {seen}") from None
            seen.append(actual)
            if actual not in pending:
                raise AssertionError(f"Expected {pending}, saw {seen}")
            pending.remove(actual)

    def quiet():
        try:
            unexpected = server.events.get(timeout=0.4)
        except Empty:
            return
        raise AssertionError(f"Unexpected request {unexpected} after {seen}")

    def click(x=510, y=340):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    def chooser(save=False):
        title = "^Save session with page addresses$" if save else "^Open Photon session$"
        xdo("key", "ctrl+s" if save else "ctrl+o")
        dialog = xdo("search", "--sync", "--onlyvisible", "--name", title)
        xdo("windowfocus", "--sync", dialog, "sleep", "0.45")
        if save:
            xdo("key", "ctrl+a", "type", "--delay", "8", str(path))
            xdo("key", "Return")
        else:
            # The disposable profile has a single Recent item, our save.
            xdo("mousemove", "--window", dialog, "235", "92", "click", "--repeat", "2", "--delay", "100", "1")
        deadline = time.monotonic() + 12
        while subprocess.run(["xdotool", "search", "--onlyvisible", "--name", title],
                             capture_output=True, timeout=3).returncode == 0 or (save and not path.is_file()):
            if time.monotonic() >= deadline:
                raise AssertionError(f"Chooser did not finish: {title}")
            time.sleep(0.08)
        xdo("windowfocus", "--sync", window)

    window = xdo("search", "--sync", "--onlyvisible", "--name", "^Photon$")
    xdo("windowfocus", "--sync", window)
    expect("/current", "/ready/current")
    click()
    expect("/current/1")

    # Reuse the live IDs in the file to force remapping on import.
    chooser(save=True)
    document = json.loads(path.read_bytes())
    desk = document["desks"][0]
    panel = desk["panels"][0]
    document.update(serial=2, nextPanel=2, desks=[
        dict(desk, title="Chosen", panels=[dict(panel, url=origin + "/chosen")]),
        dict(desk, id="desk-2", title="Skipped", panels=[dict(panel, id=2, url=origin + "/skipped")]),
    ])
    path.write_text(json.dumps(document), encoding="utf-8")

    chooser()
    expect("/current/away")
    quiet()
    xdo("key", "ctrl+w")  # A review must shield the live panel from Close.
    quiet()
    xdo("key", "Escape")
    expect("/current/shown")
    quiet()
    click()
    expect("/current/2")

    chooser()
    expect("/current/away")
    quiet()
    click(34, 297)  # Deselect Skipped.
    quiet()
    click(1091, 750)  # Add to session.
    expect("/chosen", "/ready/chosen")
    quiet()
    click()
    expect("/chosen/1")

    xdo("key", "alt+1")
    expect("/chosen/away", "/current/shown")
    quiet()
    click()
    expect("/current/3")
    xdo("key", "alt+2")
    expect("/current/away", "/chosen/shown")
    quiet()
    click()
    expect("/chosen/2")
    quiet()

    # Move the imported live panel to a new tab. The old tab stays empty.
    # The page must reappear on the new tab without a second request.
    xdo("key", "ctrl+e")
    expect("/chosen/away")
    quiet()
    click(690, 450)  # Second workspace's Move to… list.
    xdo("sleep", "0.3", "key", "End", "Return")
    quiet()
    xdo("key", "Escape")
    expect("/chosen/shown")
    quiet()
    click()
    expect("/chosen/3")
    xdo("key", "alt+2")
    expect("/chosen/away")
    quiet()
    xdo("key", "alt+3")
    expect("/chosen/shown")
    quiet()
    click()
    expect("/chosen/4")
    quiet()
    xdo("key", "ctrl+q")
    if app.wait(timeout=8) != 0:
        raise AssertionError(f"Photon exited with {app.returncode}")
    print("Photon workspace import passed", " ".join(seen))


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        _, command = next(routes(native_only=True))
        command.append(f"http://127.0.0.1:{server.server_port}/current")
        try:
            with tempfile.TemporaryFile() as log, subprocess.Popen(
                    command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
                try:
                    exercise(app, server)
                except BaseException:
                    if app.poll() is None:
                        app.kill()
                        app.wait()
                    log.seek(0)
                    sys.stderr.write(log.read().decode(errors="replace"))
                    raise
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("combine")
