# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Retry the same new-window link after freeing a slot on another workspace."""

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

from browser import Fixture, PAGES, ROOT, on_display, routes, xdo


# The trusted offer shortens the page's viewport. A counter in the original
# document proves that neither approval replaced or reloaded the source.
SOURCE = b"""<button style="position:fixed;inset:0 55% 0 0">Count</button>
<a href="/destination" target="_blank" style="position:fixed;inset:0 0 0 55%">Open link</a>
<script>
let hits = 0, before = 0;
const button = document.querySelector('button');
button.onmouseenter = () => fetch('/over');
button.onclick = () => fetch('/hit/' + (++hits));
document.querySelector('a').onclick = () => { before = innerHeight; };
onresize = () => {
    if (before && innerHeight > 0 && innerHeight < before) {
        before = 0;
        fetch('/offer');
    }
};
</script>"""


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    state = Path(os.environ["XDG_STATE_HOME"]) / edition
    checkpoint = state / "photon/session.photon"
    env = dict(os.environ, XDG_STATE_HOME=str(state))
    settle = 1.8 if edition == "VM" else 0.7

    def expect(path, pointer=None):
        deadline = time.monotonic() + 45
        while app.poll() is None and time.monotonic() < deadline:
            if pointer:
                xdo("mousemove", "--window", window, str(pointer), "340")
                pointer ^= 1
            try:
                actual = server.events.get(timeout=0.25)
            except Empty:
                continue
            if actual != path:
                raise AssertionError(f"{edition} expected {path}, got {actual}")
            return
        raise AssertionError(f"{edition} waiting for {path}, exit={app.poll()}")

    def quiet():
        try:
            path = server.events.get(timeout=settle)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {path}")

    def layout(active, counts, urls=None):
        # Recovery writes an atomic snapshot of the real panel inventory.
        # Wait for it instead of assuming that every Ctrl+T was processed.
        deadline = time.monotonic() + 75
        observed = None
        while app.poll() is None and time.monotonic() < deadline:
            if checkpoint.is_file():
                saved = json.loads(checkpoint.read_bytes())
                panels = [desk["panels"] for desk in saved["desks"]]
                observed = (saved["active"], [len(row) for row in panels])
                if observed == (f"desk-{active}", counts):
                    if urls is None or [item["url"] for item in panels[0]] == urls:
                        return
            time.sleep(0.1)
        raise AssertionError(f"{edition} expected desk {active}, panels {counts}, URLs {urls}, got {observed}")

    def click(x):
        xdo("mousemove", "--window", window, str(x), "340", "click", "1")

    def probe(count):
        # This edge of the source stays exposed below the new cascade.
        expect("/over", pointer=160)
        xdo("click", "1", "mousemove", "--window", window, "440", "89")
        expect(f"/hit/{count}")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1", "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            quiet()
            xdo("key", "ctrl+alt+r", "sleep", str(settle), "key", "Tab", "Return")
            layout(1, [1])
            source = origin + "/source"
            xdo("key", "ctrl+l", "sleep", str(settle), "type", "--delay", "16", source)
            xdo("key", "Return")
            expect("/source")
            expect("/ready/source")
            layout(1, [1], [source])
            xdo("key", "ctrl+n")
            layout(2, [1, 1], [source])
            xdo("key", "--repeat", "10", "--delay", "150", "ctrl+t")
            layout(2, [1, 11], [source])
            xdo("key", "alt+1")
            layout(1, [1, 11], [source])
            probe(1)
            click(780)
            expect("/offer")
            quiet()
            xdo("key", "ctrl+shift+o")
            quiet()
            probe(2)

            # A refused request must remain bound to its original page.
            # Require the other desk to release one slot before retrying.
            xdo("key", "alt+2")
            layout(2, [1, 11], [source])
            xdo("key", "ctrl+w")
            layout(2, [1, 10], [source])
            # Even with room available, the shortcut on a different
            # workspace must not approve the hidden source's offer.
            xdo("key", "ctrl+shift+o")
            quiet()
            xdo("key", "alt+1")
            layout(1, [1, 10], [source])
            quiet()
            probe(3)
            xdo("key", "ctrl+shift+o")
            expect("/destination")
            expect("/ready/destination")
            layout(1, [2, 10], [source, origin + "/destination"])
            probe(4)
            quiet()
            xdo("key", "ctrl+q")
            if app.wait(timeout=25) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print(f"Photon {edition} full desktop refusal, link retry and live source passed", flush=True)


def run_in_xvfb():
    PAGES.update({"/source": SOURCE, "/destination": b"Opened in a new panel"})
    for edition, command in routes():
        with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
            server.events = Queue()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                exercise(edition, command, server)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    on_display("panel_link_capacity")
