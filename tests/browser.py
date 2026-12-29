# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise both Linux editions with real input and an offline HTTP fixture."""

import argparse
import os
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time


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

# Separate targets prevent a late pointer event on the departing workspace
# from counting as input on the arriving one. Counts live only in the DOM.
WORKSPACE = b"""<button>Remember this click</button>
<script>
const path = location.pathname;
const button = document.querySelector('button');
button.style.cssText = 'position:fixed;top:10%;width:40%;height:80%;' +
    (path === '/west' ? 'left:0' : 'right:0');
let count = 0, width = 0, reported = false;
const narrower = () => innerWidth > 0 && innerWidth < width - 80;
// WebKit reports the real visibility change after each workspace switch.
document.addEventListener('visibilitychange', () => {
    if (count) fetch((document.hidden ? '/away' : '/shown') + path);
});
button.onmouseenter = () => fetch('/over' + path);
button.onclick = () => {
    if (!count) width = innerWidth;
    fetch('/live' + path + '/' + (++count) + (narrower() ? '/small' : '/large'));
};
onresize = () => {
    if (path === '/west' && count === 2 && !reported && narrower()) {
        reported = true;
        fetch('/resized');
    }
};
</script>"""

PAGES = {
    "/one": b"First",
    "/two": LINK,
    "/three": b"""Third<script>
        addEventListener('mousemove', () => fetch('/over/three'), {once:true});
        addEventListener('click', () => {
            addEventListener('blur', () => fetch('/left/three'), {once:true});
            fetch('/active/three');
        }, {once:true});
    </script>""",
    "/other": b"Other panel",
    "/west": WORKSPACE,
    "/east": WORKSPACE,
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
            self.reply(None)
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
        if page:
            self.end_headers()
            self.wfile.write(page)
        else:
            # The signal has already reached the queue. Navigation can
            # cancel its empty acknowledgement before the headers flush.
            try:
                self.end_headers()
            except (BrokenPipeError, ConnectionResetError):
                pass


def xdo(*args):
    return subprocess.check_output(["xdotool", *args], text=True, timeout=45).strip()


def clipboard_matches(expected):
    # A slow owner on the private X display can outlast an individual
    # read. Each caller retries within its deadline and requires exact text.
    try:
        result = subprocess.run(["xsel", "--clipboard", "--output", "--selectionTimeout", "500"],
                                text=True, capture_output=True, timeout=3)
    except subprocess.TimeoutExpired:
        return False
    return result.returncode == 0 and result.stdout == expected


def exercise(edition, command, server, *, confirm):
    origin = f"http://127.0.0.1:{server.server_port}"
    args = list(command)
    if confirm:
        args.extend(["--confirm", origin + "/one"])
        edition += " --confirm"
    else:
        args.append(origin + "/redirect")
        edition += " default"
    seen = []

    def expect(*paths, pointer=None):
        deadline = time.monotonic() + 20
        while True:
            if pointer:
                # A restored or newly revealed WebView may miss the initial
                # motion. Keep moving within the same target until it responds.
                x, y = pointer
                xdo("mousemove", "--window", window, str(x), str(y))
                pointer = (x ^ 1, y)
            try:
                actual = server.events.get(timeout=0.2 if pointer else 20)
                break
            except Empty:
                if not pointer or time.monotonic() >= deadline:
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

    def select_address(previous):
        # Observe the selection on this test’s private X server. A fixed
        # pause can expire before GTK focus and DOM selection both finish.
        subprocess.run(["xsel", "--clipboard", "--clear"], check=True, timeout=3)
        xdo("key", "ctrl+l")
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            xdo("key", "ctrl+c")
            if clipboard_matches(origin + previous):
                return
            time.sleep(0.1)
        raise AssertionError(f"{edition} did not select the address of {previous}")

    def visit(path, previous=None):
        if previous is not None:
            select_address(previous)
        xdo("type", "--delay", "20", origin + path)
        xdo("key", "Return")
        loaded(path)

    def click(x, y):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    def follow_link():
        # The document can finish painting just before GTK reveals its slot.
        # Wait for the pointer to enter the actual link before clicking.
        expect("/hover", pointer=(275, 265))
        xdo("click", "1")

    def explicit_navigation():
        loaded("/one")
        quiet()  # The content message must not cause a visit to /forged.
        visit("/two", "/one")
        follow_link()
        expect("/prompt")
        quiet()  # No destination request until the user approves.
        click(1090, 130)  # Open, below the menu, workspace strip and address row.
        loaded("/three")
        click(24, 89)  # Back
        loaded("/two")
        click(56, 89)  # Forward
        loaded("/three")
        xdo("key", "ctrl+r")
        loaded("/three")
        # Start on a real page, then wait for Ctrl+T to transfer focus.
        # A second Ctrl+L could select text partway through typing.
        expect("/over/three", pointer=(480, 340))
        xdo("click", "1")
        expect("/active/three")
        xdo("mousemove", "--window", window, "440", "89")
        xdo("key", "ctrl+t")
        expect("/left/three")
        visit("/other")
        xdo("key", "ctrl+w", "sleep", "0.3", "key", "ctrl+r")
        loaded("/three")  # Closing the second panel restored the first.

    def browser_navigation():
        expect("/redirect")
        expect("/landing")
        expect("/frame")
        expect("/ready/landing")
        # Append to the displayed URL. Neither the pre-redirect address nor
        # the child frame URL would produce the requested top-level path.
        select_address("/landing")
        xdo("key", "End", "type", "/next")
        xdo("key", "Return")
        loaded("/landing/next")
        follow_link()
        loaded("/form")  # No approval action in browser mode.
        expect("/input", pointer=(640, 262))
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
            xdo("mousemove", "--window", window, "400", "89")
            visit("/slow", "/submitted")
            if not server.stalled.wait(timeout=5):
                raise AssertionError(f"{edition} did not request the blocking image")
            visit("/other", "/slow")
        finally:
            server.release_image.set()
        click(24, 89)
        # Probe the actual restored page, including WebKit's page cache.
        # On a fresh visit the document also sends an HTTP and DOM signal.
        target = (320, 240)
        if expect("/slow", "/resumed/slow", pointer=target) == "/slow":
            if expect("/ready/slow", "/resumed/slow", pointer=target) == "/ready/slow":
                expect("/resumed/slow", pointer=target)
            else:
                expect("/ready/slow")

    def workspaces():
        def probe(path, count, size):
            # The hidden east view is resized only when it is shown. Its
            # right-hand button covers x=620 only after the smaller layout
            # has landed. Wait for that hit before sending the single click.
            x = 300 if path == "/west" else (620 if size == "small" else 760)
            expect("/over" + path, pointer=(x, 340))
            xdo("click", "1")
            expect(f"/live{path}/{count}/{size}")
            xdo("mousemove", "--window", window, "440", "89")

        def switch(shortcut, source, target):
            # The outgoing and incoming WebViews report independently.
            xdo("key", shortcut)
            away, shown = "/away" + source, "/shown" + target
            first = expect(away, shown)
            expect(shown if first == away else away)

        def jump(source, target):
            xdo("key", "ctrl+e")
            expect("/away" + source)
            quiet()  # Let the overview take focus without loading a site.
            # None of these shortcuts should navigate or close a hidden panel.
            xdo("key", "ctrl+w", "alt+Left", "alt+Right", "ctrl+r", "ctrl+h")
            quiet()
            xdo("type", "--delay", "25", target)
            xdo("key", "Return")
            expect("/shown" + target)

        xdo("mousemove", "--window", window, "440", "89")
        visit("/west", "/three" if confirm else "/slow")
        probe("/west", 1, "large")
        xdo("key", "ctrl+n")
        expect("/away/west")
        visit("/east")
        probe("/east", 1, "large")
        switch("alt+1", "/east", "/west")
        probe("/west", 2, "large")
        xdo("windowsize", "--sync", window, "940", "660")
        expect("/resized")
        probe("/west", 3, "small")
        switch("alt+2", "/west", "/east")
        probe("/east", 2, "small")

        # Search in both directions so accepting the first unfiltered result
        # cannot pass. Each page must retain its original in-memory counter.
        jump("/east", "/west")
        probe("/west", 4, "small")
        jump("/west", "/east")
        probe("/east", 3, "small")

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
            workspaces()
            quiet()
            xdo("key", "ctrl+q")
            if app.wait(timeout=8) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
            # Destroying a WebView can send a final visibility notification,
            # even for an already hidden workspace. No further visits are OK.
            closing = {"/away/east", "/away/west"}
            while True:
                try:
                    event = server.events.get(timeout=0.35)
                except Empty:
                    break
                if event not in closing:
                    raise AssertionError(f"{edition} unexpected event on quit: {event}")
                closing.remove(event)
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    trace = " ".join(p for p in seen if not p.startswith("/ready/"))
    print(f"Photon {edition} passed", trace, flush=True)


def routes(*, native_only=False):
    # Exercise the actual launcher when verifying a relocated package.
    if len(sys.argv) == 2:
        yield "package", [Path(sys.argv[1]) / "photon"]
        return
    if "NILWEBVIEW_PROVIDER" in os.environ:
        provider = os.environ["NILWEBVIEW_PROVIDER"]
    else:
        revision = (ROOT / "scripts/webview.rev").read_text().strip()
        provider = BUILD.parent / f"deps/provider-{revision}/native/libnilwebview.so"
    assets = [provider, ROOT / "code/photon.nildata", ROOT / "code/field.html"]
    if not native_only:
        runtime = ROOT / ".execute/djinn-runtime/nil-sdk"
        default = runtime if (runtime / "nilbuild").is_file() else runtime / "bin"
        sdk = Path(os.environ.get("NIL_SDK", default))
        yield "VM", [sdk / "nilinterpreter", "--no-ai", "--strict-bounds", BUILD / "photon.nil", "--", *assets]
    yield "native", [BUILD / "photon.native", *assets]


def run_in_xvfb():
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for edition, command in routes():
                exercise(edition, command, server, confirm=True)
                exercise(edition, command, server, confirm=False)
        finally:
            server.shutdown()
            thread.join()


def on_display(module):
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, help="test a packaged Photon directory instead of the build")
    package = parser.parse_args().package
    extra = [str(package.resolve())] if package else []
    # The test driver and Photon share a private display and a disposable profile.
    with tempfile.TemporaryDirectory(prefix="photon-test-") as profile:
        env = dict(os.environ, GDK_BACKEND="x11", GTK_A11Y="none", GSK_RENDERER="cairo",
                   GDK_SCALE="1", GDK_DPI_SCALE="1", GTK_THEME="Adwaita:dark", HOME=profile,
                   GTK_USE_PORTAL="0", GSETTINGS_BACKEND="memory",
                   XDG_CONFIG_HOME=profile + "/config", XDG_DATA_HOME=profile + "/data",
                   XDG_CACHE_HOME=profile + "/cache", XDG_STATE_HOME=profile + "/state", XDG_RUNTIME_DIR=profile,
                   NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(key, None)
        result = subprocess.run(
            ["xvfb-run", "-a", "-s", "-screen 0 1280x900x24 -nolisten tcp",
             sys.executable, "-B", "-c", f"from {module} import run_in_xvfb; run_in_xvfb()", *extra],
            cwd=ROOT / "tests", env=env)
        sys.exit(result.returncode)


if __name__ == "__main__":
    on_display("browser")
