# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Opt-in native session test. Build Photon first, then run python3 -B tests/sessions.py."""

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


# A counter held by the live document witnesses cancellation without a reload.
# The two visibility events distinguish a real review from an ignored Open.
PAGES.update({
    "/closed-only": b"Private address",
    "/first": b"First saved page",
    "/second": b"Second saved page",
    "/current": b"""<button style="position:fixed;inset:0;width:100%;height:100%">Count</button>
        <script>
        let count = 0;
        document.querySelector('button').onclick = () => fetch('/click/' + (++count));
        // WebKit can repeat the hidden notification during teardown.
        // Report actual transitions, including any unexpected reappearance.
        let hidden = document.hidden;
        document.addEventListener('visibilitychange', () => {
            if (hidden === document.hidden) return;
            hidden = document.hidden;
            if (count) fetch(hidden ? '/review' : '/resumed');
        });
        </script>""",
})


def exercise(app, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    path = Path.home() / "Reading list.photon"
    seen = []

    def expect(*paths):
        pending = list(paths)
        while pending:
            try:
                actual = server.events.get(timeout=15)
            except Empty:
                raise AssertionError(f"Timed out waiting for {pending}, saw {seen}") from None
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

    def wait_for(test, label):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline and app.poll() is None:
            result = test()
            if result:
                return result
            time.sleep(0.08)
        raise AssertionError(f"Waiting for {label}, exit={app.poll()}, saw {seen}")

    def window_named(name):
        result = subprocess.run(["xdotool", "search", "--onlyvisible", "--name", f"^{name}$"],
                                text=True, capture_output=True, timeout=3)
        return result.stdout.strip()

    def focus(window):
        xdo("windowfocus", "--sync", window)

    def click(x, y):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    def visit(route):
        xdo("key", "ctrl+l", "sleep", "0.55", "type", "--delay", "8", origin + route)
        xdo("key", "Return")
        expect(route, "/ready" + route)

    def chooser(save=False):
        title = "Save session with page addresses" if save else "Open Photon session"
        xdo("key", "ctrl+s" if save else "ctrl+o")
        dialog = wait_for(lambda: window_named(title), title)
        focus(dialog)
        # GTK populates the initial selection asynchronously after mapping.
        time.sleep(0.45)
        if save:
            xdo("key", "ctrl+a", "type", "--delay", "8", str(path))
            xdo("key", "Return")
        else:
            # The isolated GTK profile has just one Recent item, our save.
            xdo("mousemove", "--window", dialog, "235", "92", "click", "--repeat", "2", "--delay", "100", "1")
        wait_for(lambda: not window_named(title), title + " to close")
        focus(window)

    window = wait_for(lambda: window_named("Photon"), "Photon")
    focus(window)
    expect("/first", "/ready/first")
    xdo("key", "ctrl+t", "sleep", "0.4")
    visit("/second")
    quiet()
    # Drag the front caption 59 px right and 32 px down in the 1180 x 641
    # field, including an intermediate preview before releasing the button.
    xdo("mousemove", "--window", window, "460", "200", "mousedown", "1", "sleep", "0.15",
        "mousemove", "--window", window, "480", "211", "sleep", "0.15",
        "mousemove", "--window", window, "519", "232", "sleep", "0.15", "mouseup", "1", "sleep", "0.4")
    # Preview a second move and cancel it. Save must still see the release
    # point of the first drag. Switch to light so the archive tests both states.
    xdo("mousemove", "--window", window, "519", "232", "mousedown", "1", "sleep", "0.15",
        "mousemove", "--window", window, "429", "201", "sleep", "0.3", "key", "Escape",
        "sleep", "0.3", "mouseup", "1", "sleep", "0.25")
    click(1154, 46)
    quiet()
    # Keep a closed address in this window while writing a session.
    xdo("key", "ctrl+t", "sleep", "0.4")
    visit("/closed-only")
    quiet()
    xdo("key", "ctrl+w")
    quiet()
    chooser(save=True)
    wait_for(path.is_file, "saved session")
    saved = path.read_bytes()
    if b"/closed-only" in saved:
        raise AssertionError("Saved session exposed a recently closed address")
    document = json.loads(saved)
    panels = document["desks"][0]["panels"]
    if not document["light"] or document["schema"] != "photon.session.v1" or [p["url"] for p in panels] != [
            origin + "/first", origin + "/second"]:
        raise AssertionError(f"Unexpected session {document}")
    if [panels[1][key] for key in ("x", "y", "w", "h")] != [235, 166, 630, 710]:
        raise AssertionError(f"Caption drag did not persist the final rectangle {panels[1]}")

    click(1154, 46)
    quiet()
    # Close one panel so restoring also has to reserve a new native frame.
    xdo("key", "ctrl+w", "sleep", "0.35")
    visit("/current")
    quiet()
    click(510, 340)
    expect("/click/1")

    path.write_bytes(saved[:-1])
    chooser()
    quiet()
    click(510, 340)
    expect("/click/2")
    path.write_bytes(saved)

    chooser()
    expect("/review")
    quiet()
    xdo("key", "Escape")
    expect("/resumed")
    quiet()
    click(510, 340)
    expect("/click/3")

    chooser()
    expect("/review")
    quiet()
    click(881, 750)  # Review replacing all workspaces.
    quiet()  # Reviewing the replacement must not visit an address.
    click(87, 750)  # Back to selection.
    quiet()
    click(881, 750)
    quiet()
    click(1091, 750)  # Confirm visiting the reviewed addresses.
    expect("/first", "/second", "/ready/first", "/ready/second")
    quiet()
    # Replacement reuses the old workspace ID. It must still clear the
    # window's recent entries, including the one closed after the save.
    xdo("key", "ctrl+shift+t")
    quiet()
    xdo("key", "ctrl+r")
    expect("/second", "/ready/second")
    # Re-save under a second name. This checks the restored theme, z order,
    # current addresses, selection and geometry as seen by the running host.
    path = Path.home() / "Restored.photon"
    chooser(save=True)
    wait_for(path.is_file, "restored session")
    if json.loads(path.read_bytes()) != document:
        raise AssertionError("Restoring the session changed the saved layout")
    # Close the front page from the overview. Adding another copy of
    # this file must retain the closed entry on the original workspace.
    xdo("key", "ctrl+e")
    quiet()
    click(372, 450)
    quiet()
    xdo("key", "Escape")
    quiet()
    chooser()
    quiet()
    click(1091, 750)  # Add to session.
    expect("/first", "/second", "/ready/first", "/ready/second")
    quiet()
    xdo("key", "ctrl+shift+t")
    expect("/second", "/ready/second")
    quiet()
    path = Path.home() / "Combined.photon"
    chooser(save=True)
    wait_for(path.is_file, "combined session")
    combined = json.loads(path.read_bytes())
    if (combined["active"] != document["active"] or len(combined["desks"]) != 2
            or any([p["url"] for p in desk["panels"]] != [origin + "/first", origin + "/second"]
                   for desk in combined["desks"])):
        raise AssertionError(f"Reopened in the wrong workspace after import: {combined}")
    xdo("key", "ctrl+q")
    if app.wait(timeout=8) != 0:
        raise AssertionError(f"Photon exited with {app.returncode}")
    print("Photon sessions passed", " ".join(seen))


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        _, command = next(routes(native_only=True))
        command.append(f"http://127.0.0.1:{server.server_port}/first")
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
    on_display("sessions")
