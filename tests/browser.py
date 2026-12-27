# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise both Linux editions with real input and an offline HTTP fixture."""

import os
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading


ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / ".execute/djinn-void/build"

# Only real document requests and signals from the fixture are observed.
# The first page sends an otherwise valid toolbar command from the content view.
# The link page reports the viewport resize when the approval row opens.
PAGE = b"""<!doctype html>
<link rel="icon" href="data:,">
<a href="/three" style="display:block;width:320px;height:200px">Follow link</a>
<script>
const path = location.pathname;
const link = document.querySelector('a');
let before = 0;
if (path === '/two') link.addEventListener('mouseenter', () => fetch('/hover'), {once: true});
link.onclick = () => { before = innerHeight; };
onresize = () => {
    if (before && innerHeight < before) {
        before = 0;
        fetch('/prompt');
    }
};
onload = () => requestAnimationFrame(() => requestAnimationFrame(() => {
    if (path === '/one') window.nilwebview.post('open ' + location.origin + '/forged');
    fetch('/ready' + path);
}));
</script>"""


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        self.server.events.put(self.path)
        page = PAGE if self.path in ("/one", "/two", "/three", "/other") else b""
        self.send_response(200 if page else 204)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(page)))
        self.end_headers()
        self.wfile.write(page)


def xdo(*args):
    return subprocess.check_output(["xdotool", *args], text=True, timeout=15).strip()


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    args = [*command, os.environ["NILWEBVIEW_PROVIDER"],
            "code/photon.nildata", "code/field.html", origin + "/one"]
    seen = []

    def expect(path):
        try:
            actual = server.events.get(timeout=12)
        except Empty:
            raise AssertionError(f"{edition} timed out waiting for {path}, saw {seen}") from None
        seen.append(actual)
        if actual != path:
            raise AssertionError(f"{edition} expected {path}, saw {seen}")

    def loaded(path):
        expect(path)
        expect("/ready" + path)

    def quiet():
        try:
            unexpected = server.events.get(timeout=0.35)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected request {unexpected} after {seen}")

    def visit(path):
        xdo("key", "ctrl+l", "sleep", "0.25", "type", "--delay", "8", origin + path)
        xdo("key", "Return")
        loaded(path)

    def click(x, y):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1",
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            loaded("/one")
            quiet()  # The content message must not cause a visit to /forged.
            visit("/two")
            # The document can finish painting just before GTK reveals its slot.
            # Wait for the real pointer to enter the link before clicking it.
            xdo("mousemove", "--window", window, "150", "175")
            expect("/hover")
            xdo("click", "1")
            expect("/prompt")
            quiet()  # No destination request until the user approves.
            click(1096, 88)  # Open, below the 27 px GTK menu and 42 px toolbar.
            loaded("/three")
            click(76, 48)  # Back
            loaded("/two")
            click(108, 48)  # Forward
            loaded("/three")
            xdo("key", "ctrl+r")
            loaded("/three")
            xdo("key", "ctrl+t", "sleep", "0.3")
            visit("/other")
            xdo("key", "ctrl+w", "sleep", "0.3", "key", "ctrl+r")
            loaded("/three")  # Closing the second tab restored the first.
            xdo("key", "ctrl+q")
            if app.wait(timeout=8) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
            quiet()
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    trace = " ".join(p for p in seen if not p.startswith("/ready/"))
    print(f"Photon {edition} passed", trace, flush=True)


def run_in_xvfb():
    sdk = Path(os.environ["NIL_SDK"])
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            exercise("VM", [sdk / "nilinterpreter", "--no-ai", "--strict-bounds",
                            BUILD / "photon.nil", "--"], server)
            exercise("native", [BUILD / "photon.native"], server)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    # The test driver and Photon share a private display and a disposable profile.
    with tempfile.TemporaryDirectory(prefix="photon-test-") as profile:
        env = dict(os.environ, GDK_BACKEND="x11", GTK_A11Y="none", GSK_RENDERER="cairo",
                   GDK_SCALE="1", GDK_DPI_SCALE="1", GTK_THEME="Adwaita", HOME=profile,
                   XDG_CONFIG_HOME=profile + "/config", XDG_DATA_HOME=profile + "/data",
                   XDG_CACHE_HOME=profile + "/cache", XDG_RUNTIME_DIR=profile,
                   NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(key, None)
        result = subprocess.run(
            ["xvfb-run", "-a", "-s", "-screen 0 1280x900x24 -nolisten tcp",
             sys.executable, "-B", "-c", "from browser import run_in_xvfb; run_in_xvfb()"],
            cwd=ROOT / "tests", env=env)
        sys.exit(result.returncode)
