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

# A readiness request comes from the rendered document, after its subframes
# load. A child promoted to the main document cannot satisfy the parent check.
READY = b"""<script>
const ready = () => requestAnimationFrame(() => requestAnimationFrame(() => {
    if (window !== top) return;
    const path = location.pathname;
    if (path === '/landing' &&
        !document.querySelector('iframe').contentDocument.getElementById('child')) {
        fetch('/missing-frame');
        return;
    }
    if (path === '/one') window.nilwebview.post('open ' + location.origin + '/forged');
    fetch('/ready' + path);
}));
if (location.pathname === '/slow') {
    // A stopped document can be restored without another load or pageshow.
    // Confirm that the restored document actually receives pointer input.
    addEventListener('DOMContentLoaded', ready);
    addEventListener('mousemove', () => fetch('/resumed' + location.pathname), {once: true});
} else {
    addEventListener('load', ready);
}
</script>"""

# The link reports the viewport resize when the approval row opens.
LINK = b"""<a style="display:block;width:320px;height:200px">Follow link</a>
<script>
const link = document.querySelector('a');
link.href = location.pathname === '/two' ? '/three' : '/form';
link.addEventListener('mouseenter', () => fetch('/hover'), {once: true});
let before = 0;
link.onclick = () => { before = innerHeight; };
onresize = () => {
    if (before && innerHeight < before) {
        before = 0;
        fetch('/prompt');
    }
};
</script>"""

PAGES = {
    "/one": b"First",
    "/two": LINK,
    "/three": b"Third",
    "/other": b"Other tab",
    "/slow": b'<p>Still loading</p><img src="/held-image" alt="">',
    "/landing": b'<iframe src="/frame"></iframe>',
    "/frame": b'<p id="child">Child document</p>',
    "/landing/next": LINK,
    "/form": b"""<form method="post" action="/submitted" autocomplete="off">
        <input name="message" style="margin-left:360px;width:320px;height:150px"
            onmouseenter="this.onmouseenter=null; fetch('/input')"
            onfocus="fetch('/focused')">
        <button>Send</button>
    </form>""",
}


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path == "/held-image":
            # This request and the DOM signal may arrive in either order.
            self.server.stalled.set()
            if not self.server.release_image.wait(timeout=25):
                self.server.events.put("timed out holding the image")
            try:
                self.reply(None)
            except (BrokenPipeError, ConnectionResetError):
                pass  # WebKit may have cancelled the request on navigation.
            return
        self.server.events.put(self.path)
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/landing")
            self.send_header("Content-Length", "0")
            self.end_headers()
        else:
            self.reply(PAGES.get(self.path))

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode("ascii")
        self.server.events.put(f"POST {self.path} {body}")
        self.reply(b"Form received")

    def reply(self, content):
        page = b""
        if content is not None:
            page = b'<!doctype html><link rel="icon" href="data:,">' + content + READY
        self.send_response(200 if page else 204)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(page)))
        self.end_headers()
        self.wfile.write(page)


def xdo(*args):
    return subprocess.check_output(["xdotool", *args], text=True, timeout=15).strip()


def exercise(edition, command, server, *, confirm):
    origin = f"http://127.0.0.1:{server.server_port}"
    args = [*command, os.environ["NILWEBVIEW_PROVIDER"],
            "code/photon.nildata", "code/field.html"]
    if confirm:
        args.extend(["--confirm", origin + "/one"])
        edition += " --confirm"
    else:
        args.append(origin + "/redirect")
        edition += " default"
    seen = []

    def expect(*paths):
        try:
            actual = server.events.get(timeout=12)
        except Empty:
            raise AssertionError(f"{edition} timed out waiting for {paths}, saw {seen}") from None
        seen.append(actual)
        if actual not in paths:
            raise AssertionError(f"{edition} expected {paths}, saw {seen}")
        return actual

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

    def follow_link():
        # The document can finish painting just before GTK reveals its slot.
        # Wait for the pointer to enter the actual link before clicking.
        xdo("mousemove", "--window", window, "150", "175")
        expect("/hover")
        xdo("click", "1")

    def explicit_navigation():
        loaded("/one")
        quiet()  # The content message must not cause a visit to /forged.
        visit("/two")
        follow_link()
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

    def browser_navigation():
        expect("/redirect")
        expect("/landing")
        expect("/frame")
        expect("/ready/landing")
        # Append to the displayed URL. Neither the pre-redirect address nor
        # the child frame URL would produce the requested top-level path.
        xdo("key", "ctrl+l", "sleep", "0.25", "key", "End", "type", "/next")
        xdo("key", "Return")
        loaded("/landing/next")
        follow_link()
        loaded("/form")  # No approval action in browser mode.
        xdo("mousemove", "--window", window, "520", "150")
        expect("/input")
        xdo("click", "1")
        expect("/focused")
        xdo("type", "--delay", "8", "two words")
        xdo("key", "Return")
        expect("POST /submitted message=two+words")
        expect("/ready/submitted")
        quiet()  # Reject a replay or a second, GET-based submission.

        # Leave an already committed document before its resource finishes.
        # Replacing the WebView here would silently lose its Back history.
        server.stalled = threading.Event()
        server.release_image = threading.Event()
        try:
            xdo("mousemove", "--window", window, "400", "48")
            visit("/slow")
            if not server.stalled.wait(timeout=5):
                raise AssertionError(f"{edition} did not request the blocking image")
            visit("/other")
        finally:
            server.release_image.set()
        click(76, 48)
        # Probe the actual restored page, including WebKit's page cache.
        # On a fresh visit the document also sends an HTTP and DOM signal.
        xdo("mousemove", "--window", window, "320", "240")
        first = expect("/slow", "/resumed/slow")
        if first == "/slow":
            seen_first = expect("/ready/slow", "/resumed/slow")
            expect("/resumed/slow" if seen_first == "/ready/slow" else "/ready/slow")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1",
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            xdo("mousemove", "--window", window, "600", "400")
            if confirm:
                explicit_navigation()
            else:
                browser_navigation()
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
            vm = [sdk / "nilinterpreter", "--no-ai", "--strict-bounds", BUILD / "photon.nil", "--"]
            for edition, command in (("VM", vm), ("native", [BUILD / "photon.native"])):
                exercise(edition, command, server, confirm=True)
                exercise(edition, command, server, confirm=False)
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
