# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise workspace import and selective saving with live Linux panels."""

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
document.onclick = () => {
    ++count;
    // A browser can navigate beyond the portable address length limit.
    if (location.pathname === '/current' && count === 4)
        history.replaceState({}, '', '?long=' + 'x'.repeat(4400));
    fetch(location.pathname + '/' + count);
};
document.onvisibilitychange = () => {
    // The new URL must appear in later saves, never in the review that
    // was already open when this document was hidden.
    if (document.hidden && location.pathname === '/chosen' && count === 5)
        history.replaceState({}, '', '?after=review');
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

    def visible(title):
        return subprocess.run(["xdotool", "search", "--onlyvisible", "--name", title],
                              capture_output=True, timeout=3).returncode == 0

    def resize_review():
        for width, height in (("940", "660"), ("1180", "780")):
            xdo("windowsize", "--sync", window, width, height)
            quiet()

    def chooser(save_to=None, *, selected=False):
        if selected:
            title = "^Save selected workspaces$"
            click(1091, 750)  # Save selected…
        else:
            title = "^Save session with page addresses$" if save_to else "^Open Photon session$"
            xdo("key", "ctrl+s" if save_to else "ctrl+o")
        dialog = xdo("search", "--sync", "--onlyvisible", "--name", title)
        xdo("windowfocus", "--sync", dialog, "sleep", "0.45")
        if save_to:
            xdo("key", "ctrl+a", "type", "--delay", "8", str(save_to))
            xdo("key", "Return")
        elif selected:
            xdo("key", "Escape")
        else:
            # The disposable profile has a single Recent item, our save.
            xdo("mousemove", "--window", dialog, "235", "92", "click", "--repeat", "2", "--delay", "100", "1")
        deadline = time.monotonic() + 12
        while visible(title) or (save_to and not save_to.is_file()):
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
    chooser(path)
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
    resize_review()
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

    def review():
        xdo("key", "ctrl+alt+s")
        expect("/chosen/away")
        quiet()

    def resume(count):
        expect("/chosen/shown")
        quiet()
        click()
        expect(f"/chosen/{count}")
        quiet()

    # The review owns the keyboard. Whole-session Save must be ignored.
    # The focused checkbox is the only selection, so Space disables saving.
    review()
    xdo("key", "ctrl+s")
    quiet()
    if visible("^Save "):
        raise AssertionError("Ctrl+S opened a chooser during selective save")
    xdo("key", "space")
    quiet()
    click(1091, 750)
    quiet()
    if visible("^Save "):
        raise AssertionError("An empty workspace selection opened a chooser")
    xdo("key", "Escape")
    resume(5)

    # The third desk receives fresh IDs when saved on its own. Check the
    # complete file so an unrelated URL or a stale ID cannot go unnoticed.
    current = Path.home() / "Current desk.photon"
    review()
    chooser(current, selected=True)
    resume(6)
    chosen = dict(panel, url=origin + "/chosen")
    third = dict(desk, title="Workspace 3", panels=[chosen])
    single = dict(document, serial=1, nextPanel=1, active="desk-1", desks=[third])
    if json.loads(current.read_bytes()) != single:
        raise AssertionError(f"Unexpected current workspace file: {current.read_text()}")

    # Add the empty second desk. Cancelling the chooser must return to
    # this exact selection without revealing or reloading either page.
    together = Path.home() / "Two desks.photon"
    review()
    click(34, 297)
    quiet()
    resize_review()
    chooser(selected=True)  # Escape from the native chooser.
    quiet()
    chooser(together, selected=True)
    resume(7)
    chosen = dict(chosen, url=origin + "/chosen?after=review")
    third = dict(third, panels=[chosen])
    second = dict(desk, title="Chosen", panels=[])
    pair = dict(single, serial=2, active="desk-2", desks=[second, dict(third, id="desk-2")])
    if json.loads(together.read_bytes()) != pair:
        raise AssertionError(f"Unexpected selected workspaces: {together.read_text()}")

    # Save the whole desktop again to prove its IDs, order and active
    # workspace did not change. Both live pages must still accept input.
    complete = Path.home() / "Complete.photon"
    chooser(complete)
    live = dict(document, serial=3, active="desk-3", desks=[
        desk, dict(second, id="desk-2"), dict(third, id="desk-3", panels=[dict(chosen, id=2)])])
    if json.loads(complete.read_bytes()) != live:
        raise AssertionError(f"Selective save changed the live session: {complete.read_text()}")
    xdo("key", "alt+1")
    expect("/chosen/away", "/current/shown")
    quiet()
    click()
    expect("/current/4")
    quiet()

    # A long URL on the active desk disables that row, leaving the empty
    # second desk as the first eligible keyboard target.
    xdo("key", "ctrl+alt+s")
    expect("/current/away")
    quiet()
    xdo("key", "space")
    empty = Path.home() / "Empty desk.photon"
    chooser(empty, selected=True)
    expect("/current/shown")
    quiet()
    if json.loads(empty.read_bytes()) != dict(single, nextPanel=0, desks=[second]):
        raise AssertionError("A workspace with an unsupported URL affected an unrelated save")
    click()
    expect("/current/5")
    quiet()
    xdo("key", "ctrl+q")
    if app.wait(timeout=8) != 0:
        raise AssertionError(f"Photon exited with {app.returncode}")
    print("Photon workspace import and selective save passed", " ".join(seen))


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
