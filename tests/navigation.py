# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise panel keyboard focus and workspace tab order on a private display."""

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

from browser import Fixture, PAGES, clipboard_matches, on_display, routes, xdo


# Each document retains its own input and caret. Raising a panel without
# moving keyboard focus cannot produce the next expected value.
PAGES["/p1"] = PAGES["/p2"] = PAGES["/p3"] = b"""
<input style="position:fixed;inset:0;width:100%;height:100%" autocomplete="off">
<script>
const field = document.querySelector('input'), path = location.pathname;
// Closing the native chooser may briefly return focus to the last input.
field.onfocus = () => { if (field.value !== 'abcd') fetch('/focus' + path); };
field.oninput = () => fetch('/text' + path + '/' + field.value);
field.onblur = () => { if (path !== '/p3' && field.value === 'a') fetch('/left' + path); };
// WebKit can repeat the hidden notification when the session is replaced.
let hidden = document.hidden;
if (path === '/p1') document.onvisibilitychange = () => {
    if (hidden !== document.hidden && field.value) fetch(document.hidden ? '/away' : '/shown');
    hidden = document.hidden;
};
</script>"""


def exercise(edition, app, server, path):
    origin = f"http://127.0.0.1:{server.server_port}"
    seen = []
    # Five frames and three sites share one interpreter event pump. For
    # transitions with no server acknowledgement, allow the VM time to
    # deliver the toolbar command before injecting a native shortcut.
    vm = edition == "VM"
    settle = 2.1 if vm else 0.8

    def expect(*paths):
        # Restoring pages can interleave requests from several processes.
        pending = list(paths)
        while pending:
            try:
                actual = server.events.get(timeout=20)
            except Empty:
                raise AssertionError(f"{edition} waiting for {pending}, exit={app.poll()}, saw {seen}") from None
            seen.append(actual)
            if actual not in pending:
                raise AssertionError(f"{edition} expected {pending}, saw {seen}")
            pending.remove(actual)

    def quiet(seconds=0.45):
        try:
            actual = server.events.get(timeout=seconds)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {actual} after {seen}")

    def click(x, y):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    def type_into(index, value):
        expect(f"/focus/p{index}")
        xdo("key", value[-1])
        expect(f"/text/p{index}/{value}")

    def selected_text(expected):
        # Verify WebKit or GTK has actually focused the field before
        # typing or pressing Return. This clipboard belongs to Xvfb.
        subprocess.run(["xsel", "--clipboard", "--clear"], check=True, timeout=3)
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            xdo("key", "ctrl+a", "ctrl+c")
            if clipboard_matches(expected):
                return
            time.sleep(0.1)
        raise AssertionError(f"{edition} could not select {expected!r}")

    def drag(start, end, *, y=46, cancel=False):
        pause = "0.45" if vm else "0.12"
        xdo("mousemove", "--window", window, str(start), "46", "mousedown", "1", "sleep", pause,
            "mousemove", "--window", window, str((start + end) // 2), "46", "sleep", pause,
            "mousemove", "--window", window, str(end), str(y), "sleep", "0.6" if vm else "0.15")
        if cancel:
            xdo("key", "Escape", "sleep", "0.3")
        xdo("mouseup", "1")
        quiet(settle)  # A stray click on the background workspace would reveal p1.

    def chooser(save=False):
        title = "^Save session with page addresses$" if save else "^Open Photon session$"
        xdo("key", "ctrl+s" if save else "ctrl+o")
        dialog = xdo("search", "--sync", "--onlyvisible", "--name", title)
        xdo("windowfocus", "--sync", dialog, "sleep", "0.45")
        if save:
            xdo("key", "ctrl+a", "type", "--delay", "8", str(path))
            selected_text(str(path))
            xdo("key", "Return")
        else:
            # This edition's private GTK profile has a single Recent item.
            xdo("mousemove", "--window", dialog, "235", "92", "click", "--repeat", "2", "--delay", "100", "1")
        deadline = time.monotonic() + 15
        while ((save and not path.is_file()) or
               subprocess.run(["xdotool", "search", "--onlyvisible", "--name", title],
                              capture_output=True, timeout=3).returncode == 0):
            if time.monotonic() >= deadline:
                raise AssertionError(f"{edition} chooser did not finish: {title}")
            time.sleep(0.08)
        xdo("windowfocus", "--sync", window)

    window = xdo("search", "--sync", "--onlyvisible", "--name", "^Photon$")
    xdo("windowfocus", "--sync", window)
    for index in (1, 2, 3):
        if index > 1:
            xdo("key", "ctrl+t")
            expect(f"/left/p{index - 1}")
            xdo("sleep", "0.4", "type", "--delay", "16", origin + f"/p{index}")
            xdo("key", "Return")
        expect(f"/p{index}", f"/ready/p{index}")
        click(510, 340)
        type_into(index, "a")

    # A cycle based on the mutating front-to-back stack skips the middle panel.
    for index, value in ((1, "ab"), (2, "ab"), (3, "ab"), (1, "abc")):
        xdo("key", "ctrl+F6")
        type_into(index, value)
    for index in (3, 2):
        xdo("key", "ctrl+shift+F6")
        type_into(index, "abc")

    # The overview must keep all pages hidden and leave the stack untouched.
    # The saved order below also catches a silent change behind the overview.
    xdo("key", "ctrl+e")
    expect("/away")
    quiet()
    xdo("key", "ctrl+F6")
    quiet()
    xdo("key", "Escape")
    expect("/shown")
    xdo("key", "ctrl+n")
    expect("/away")
    quiet(settle)
    xdo("key", "ctrl+n")
    quiet(settle)
    xdo("key", "ctrl+shift+f")
    quiet(settle)
    # Pull a background tab out of the strip, then move it to the second
    # slot and cancel a drag back. Cancellation should leave Stage intact.
    drag(435, 435, y=90)
    drag(435, 589)
    drag(550, 410, cancel=True)
    # On a blank panel, the disabled page controls are skipped on the
    # way back from the address. Traverse theme, Save, Open, Downloads,
    # new workspace and the rename pencil to reach the active title.
    xdo("key", "ctrl+l", "sleep", str(settle), "key", "--repeat", "7", "--delay", "140", "shift+Tab",
        "sleep", "0.3", "key", "ctrl+shift+Left")
    quiet(settle)
    xdo("mousemove", "--window", window, "555", "46", "click", "--repeat", "2", "--delay", "110", "1")
    if vm:
        quiet(0.8)
    selected_text("Workspace 3")
    xdo("type", "--delay", "15", "Experiments")
    selected_text("Experiments")
    xdo("key", "Return")
    quiet(3.5 if vm else settle)
    chooser(save=True)
    saved = json.loads(path.read_bytes())
    desks = saved["desks"]
    if (saved["active"] != "desk-3" or [d["id"] for d in desks] != ["desk-2", "desk-3", "desk-1"]
            or desks[1]["stage"] != desks[1]["panels"][0]["id"] or desks[1]["title"] != "Experiments"
            or [p["url"] for p in desks[2]["panels"]] != [origin + f"/p{i}" for i in (1, 3, 2)]):
        raise AssertionError(f"{edition} unexpected selection, tab order or panel stack: {saved}")
    xdo("key", "alt+3")
    expect("/shown")
    xdo("key", "ctrl+F6")
    type_into(3, "abcd")

    chooser()
    expect("/away")
    quiet(settle)
    xdo("key", "ctrl+shift+F6")  # The session review also owns the keyboard.
    quiet()
    click(881, 750)  # Review full replacement.
    quiet(settle)
    click(1091, 750)
    xdo("sleep", "3.5" if vm else "0.7", "key", "alt+3")
    expect("/p1", "/p2", "/p3", "/ready/p1", "/ready/p2", "/ready/p3")
    click(510, 340)
    type_into(2, "z")  # The saved front panel now has a fresh document.
    xdo("key", "ctrl+q")
    if app.wait(timeout=15) != 0:
        raise AssertionError(f"{edition} exited with {app.returncode}")
    print(f"Photon {edition} panel cycling and workspace reorder passed", flush=True)


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for edition, command in routes():
                server.events = Queue()
                home = Path.home() / edition
                home.mkdir()
                env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "data"))
                args = [*command, f"http://127.0.0.1:{server.server_port}/p1"]
                with tempfile.TemporaryFile() as log, subprocess.Popen(
                        args, cwd=home, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
                    try:
                        exercise(edition, app, server, home / "Reordered.photon")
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
    on_display("navigation")
