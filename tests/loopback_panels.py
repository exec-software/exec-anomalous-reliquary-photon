# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Render a loopback fixture, refuse a new origin and supersede a pending fetch."""

from contextlib import suppress
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
from queue import Empty, Queue
import select
import socket
import subprocess
import sys
import tempfile
import threading
import time

from PIL import ImageGrab

from browser import ROOT, on_display, xdo
from document_panels import DOCUMENT, panel_broker, shutdown
from engine_worker import check_worker, renderer_pid


ENTRY = "/entry?test=loopback"
FIRST = "/first?view=panel"
HELD = "/held"
LAST = "/replacement"
PAGES = {FIRST: "50388a", HELD: "b64d2a", LAST: "268169"}


class Site(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        private = ("Cookie", "Authorization", "Proxy-Authorization", "Referer")
        unexpected = [key for key in private if key in self.headers]
        if self.headers.get_all("Host") != [f"127.0.0.1:{self.server.server_port}"]:
            unexpected.append("Host")
        self.server.events.put((self.path, unexpected))
        if self.path == ENTRY:
            self.send_response(302)
            self.send_header("Location", next(self.server.locations, "/unexpected"))
            self.send_header("Set-Cookie", "color=violet; Path=/")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if self.path not in PAGES:
            self.send_error(404)
            return
        content = DOCUMENT.replace("50388a", PAGES[self.path]).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        if self.path == HELD:
            # Leave the broker waiting for the rest of the HTML. The client
            # must close this connection before its request deadline.
            self.wfile.write(content[:8])
            self.server.pending.set()
            self.connection.settimeout(3)
            try:
                if not self.connection.recv(1):
                    self.server.cancelled.set()
            except ConnectionResetError:
                self.server.cancelled.set()
            except TimeoutError:
                pass
            self.server.release.wait(12)
            with suppress(BrokenPipeError, ConnectionResetError):
                self.wfile.write(content[8:])
            self.server.sent.set()
        else:
            self.wfile.write(content)


def check_session(window):
    path = Path.home() / "Session.photon"
    xdo("key", "ctrl+s")
    dialog = xdo("search", "--sync", "--onlyvisible", "--name",
                 "^Save session with page addresses$")
    xdo("windowfocus", "--sync", dialog, "sleep", "0.45", "key", "Return")
    deadline = time.monotonic() + 12
    while not path.is_file():
        if time.monotonic() >= deadline:
            raise AssertionError("No saved session")
        time.sleep(0.08)
    xdo("windowfocus", "--sync", window)
    raw = path.read_bytes()
    pages = json.loads(raw)["desks"][0]["panels"]
    if len(pages) != 1 or pages[0]["url"] or any(
            value in raw for value in (b"127.0.0.1", ENTRY.encode(), b"Visible light", b"300000")):
        raise AssertionError("Saved a loopback address or page contents")


def exercise(launcher, site, other):
    origin = f"http://127.0.0.1:{site.server_port}"
    foreign = f"http://127.0.0.1:{other.getsockname()[1]}"
    site.locations = iter([FIRST, foreign + "/wrong-port", HELD, origin + LAST, HELD])
    # A listening socket can catch an unexpected connection even if no
    # request headers arrive. It is never drained during this test.
    env = dict(os.environ, http_proxy=foreign, HTTP_PROXY=foreign, no_proxy="", NO_PROXY="")

    def same_origin():
        if select.select([other], [], [], 0)[0]:
            raise AssertionError("Contacted a proxy or a different port")

    def confined_worker():
        pid = renderer_pid(broker)
        check_worker(Path(f"/proc/{pid}"), broker)
        for child in (app.pid, broker, pid):
            args = Path(f"/proc/{child}/cmdline").read_bytes()
            if ENTRY.encode() in args or (child != app.pid and origin.encode() in args):
                raise AssertionError("Exposed the loopback target in child arguments")
        return pid

    def expect(*paths):
        for expected in paths:
            try:
                path, unexpected = site.events.get(timeout=12)
            except Empty:
                same_origin()
                raise AssertionError(f"Waiting for {expected}, exit={app.poll()}") from None
            if path != expected or unexpected:
                raise AssertionError(f"Expected {expected}, received {path}, bad headers {unexpected}")

    def frame(label, *, resized=False):
        deadline = time.monotonic() + 15
        while app.poll() is None and time.monotonic() < deadline:
            same_origin()
            image = ImageGrab.grab(bbox=(0, 0, 1180, 780)).convert("RGB")
            if label == "refused":
                # The primary retry button is centered below the failure.
                area = image.crop((430, 405, 760, 580))
                colors = {rgb: n for n, rgb in area.getcolors(area.width * area.height)}
                ready = colors.get((225, 222, 217), 0) > 1200
            else:
                # The empty reading acquires gold glyphs only if scripts run.
                area = image.crop((130, 175, 570, 295))
                colors = {rgb: n for n, rgb in area.getcolors(area.width * area.height)}
                if (255, 207, 104) in colors:
                    raise AssertionError("Executed the inline script in loopback mode")
                color = tuple(bytes.fromhex(PAGES[label]))
                middle = 490 if resized else 590
                # A completed resize must move the 50% bar boundary, which
                # distinguishes the new layout from the previous canvas.
                ready = colors.get(color, 0) > 3000 and any(
                    image.getpixel((middle - 15, y)) == color
                    and image.getpixel((middle + 15, y)) == (23, 37, 58)
                    for y in range(175, 230, 5))
            if ready:
                if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                    name = "resized" if resized else label.strip("/").split("?")[0]
                    image.save(Path(folder) / f"loopback-{name}.png")
                return
            time.sleep(0.08)
        raise AssertionError(f"Missing {label} frame, exit={app.poll()}")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            [launcher, "loopback", origin + ENTRY], env=env, cwd=Path.home(),
            stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            expect(ENTRY, FIRST)
            frame(FIRST)
            broker = panel_broker(app.pid)
            first = confined_worker()
            check_session(window)

            xdo("key", "ctrl+r")
            expect(ENTRY)
            frame("refused")
            xdo("key", "ctrl+r")
            expect(ENTRY, HELD)
            if not site.pending.wait(3):
                raise AssertionError("Response did not reach the body")
            xdo("key", "ctrl+r")
            expect(ENTRY, LAST)
            if not site.cancelled.wait(4):
                raise AssertionError("Reload left the pending request open")
            frame(LAST)
            worker = confined_worker()
            if worker == first:
                raise AssertionError("Reused the original document worker")

            site.release.set()
            if not site.sent.wait(3):
                raise AssertionError("The late response was not attempted")
            # A resize asks the surviving document to lay itself out again.
            xdo("windowsize", "--sync", window, "980", "740")
            frame(LAST, resized=True)
            if renderer_pid(broker) != worker:
                raise AssertionError("Resize replaced the freshly loaded document")
            # Home must cancel a pending request and leave a Start page.
            # A later Reload on that page cannot contact the old server.
            site.release.clear()
            site.cancelled.clear()
            site.pending.clear()
            site.sent.clear()
            xdo("key", "ctrl+r")
            expect(ENTRY, HELD)
            if not site.pending.wait(3):
                raise AssertionError("Home case did not reach the pending body")
            xdo("key", "ctrl+h")
            if not site.cancelled.wait(4):
                raise AssertionError("Home left the old connection open")
            site.release.set()
            if not site.sent.wait(3):
                raise AssertionError("No late body after Home")
            xdo("key", "ctrl+r", "sleep", "0.45")
            shutdown(app, broker, worker)
            # File mode accepts --scripts. The network mode must refuse
            # that option before sending even the initial request.
            refused = subprocess.run([launcher, "loopback", "--scripts", origin + ENTRY],
                                     env=env, cwd=Path.home(), stdout=log,
                                     stderr=subprocess.STDOUT, timeout=15)
            if refused.returncode <= 0:
                raise AssertionError("Did not reject loopback script opt-in cleanly")
            same_origin()
            if not site.events.empty():
                raise AssertionError("Unexpected additional fetch")
        except BaseException:
            if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                ImageGrab.grab().save(Path(folder) / "loopback-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
        finally:
            site.release.set()
    print("Photon loopback origins, script policy, session privacy and cancellation passed")


def run_in_xvfb():
    launcher = (Path(sys.argv[1]) if len(sys.argv) == 2 else ROOT) / "photon"
    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as site, socket.socket() as other:
        other.bind(("127.0.0.1", 0))
        other.listen()
        site.events = Queue()
        site.pending = threading.Event()
        site.cancelled = threading.Event()
        site.release = threading.Event()
        site.sent = threading.Event()
        thread = threading.Thread(target=site.serve_forever, daemon=True)
        thread.start()
        try:
            exercise(launcher, site, other)
        finally:
            site.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("loopback_panels")
