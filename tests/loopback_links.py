# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise link hit testing and history on the native, isolated page engine."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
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

from PIL import Image, ImageChops, ImageGrab

from browser import ROOT, on_display, xdo
from document_panels import panel_broker, shutdown
from engine_worker import renderer_pid
from loopback_panels import check_session


ENTRY = "/entry"
INDEX = "/docs/guide/index?edition=one"
ARTICLE = "/docs/part?number=1&view=full"
BRANCH = "/docs/guide/index?edition=two"
HELD = "/pending"
PURPLE, BLUE, GREEN, ORANGE = "#694ca5", "#26699b", "#338454", "#b84d23"
NESTED, QUERY, OTHER, SCRIPT, PENDING = "#ffcf68", "#76facc", "#ffa3cd", "#c7b9fa", "#fddf29"


def document(color, content):
    return f"""<!doctype html><style>
body {{ background:#17253a; color:#f2f6ff; font-size:26px; margin:0 }}
header {{ background:{color}; width:50% }}
section {{ padding:14px; width:50% }}
a {{ color:#122433; font-weight:bold }}
</style><body><header>Library</header>{content}</body>""".encode()


class Site(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        self.server.events.put(self.path)
        if self.path == ENTRY:
            self.send_response(302)
            self.send_header("Location", INDEX)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if self.path == INDEX:
            page = document(PURPLE, f"""
<section>Choose the next chapter:
<a href="../part?number=1&amp;view=full"><strong style="background:{NESTED}">Article</strong></a></section>
<section><a href="?edition=two" style="background:{QUERY}">Revision</a></section>
<section><a href="{self.server.foreign}" style="background:{OTHER}">Different-port</a></section>
<section><a href="javascript:fetch('/script')" style="background:{SCRIPT}">Script</a></section>""")
        elif self.path == ARTICLE:
            # Distinguish a completed Reload from the still-visible previous frame.
            page = document(next(self.server.colors, BLUE), "<section>Article</section>")
        elif self.path == BRANCH:
            page = document(ORANGE, f'<section><a href="{HELD}" style="background:{PENDING}">Wait</a></section>')
        elif self.path == HELD:
            page = document(BLUE, "<section>Late response</section>")
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(page)))
        self.end_headers()
        if self.path != HELD:
            self.wfile.write(page)
            return
        self.wfile.write(page[:8])
        self.server.pending.set()
        self.connection.settimeout(3)
        try:
            if not self.connection.recv(1):
                self.server.cancelled.set()
        except ConnectionResetError:
            self.server.cancelled.set()
        except TimeoutError:
            pass


def bounds(image, color):
    # Locate solid inline backgrounds even when the glyphs split the region.
    channels = ImageChops.difference(image, Image.new("RGB", image.size, color)).split()
    distance = ImageChops.lighter(ImageChops.lighter(*channels[:2]), channels[2])
    return distance.point([255] + [0] * 255).getbbox()


def exercise(launcher, site, other):
    origin = f"http://127.0.0.1:{site.server_port}"
    site.foreign = f"http://127.0.0.1:{other.getsockname()[1]}/refused"

    def same_origin():
        if select.select([other], [], [], 0)[0]:
            raise AssertionError("A link contacted the other port")

    def expect(*paths):
        for path in paths:
            try:
                actual = site.events.get(timeout=15)
            except Empty:
                same_origin()
                raise AssertionError(f"Missing request for {path}, exit={app.poll()}") from None
            if actual != path:
                raise AssertionError(f"Expected {path}, received {actual}")

    def quiet():
        try:
            extra = site.events.get(timeout=0.35)
        except Empty:
            same_origin()
            return
        raise AssertionError(f"Unexpected request for {extra}")

    def frame(color, *, narrower_than=None):
        deadline = time.monotonic() + 15
        while app.poll() is None and time.monotonic() < deadline:
            same_origin()
            image = ImageGrab.grab(bbox=(0, 0, 1180, 780)).convert("RGB")
            box = bounds(image, color)
            if box and box[2] - box[0] > 200 and box[3] - box[1] > 15:
                if narrower_than is None or box[2] - box[0] < narrower_than:
                    if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                        image.save(Path(folder) / f"links-{color[1:]}.png")
                    return image
            time.sleep(0.08)
        raise AssertionError(f"Missing frame {color}, exit={app.poll()}")

    def click(x, y):
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")

    def activate(image, color):
        box = bounds(image, color)
        if not box:
            raise AssertionError(f"Missing text with background {color}")
        left, top, right, bottom = box
        click((left + right) // 2, (top + bottom) // 2)

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            [launcher, "loopback", origin + ENTRY], cwd=Path.home(),
            stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            expect(ENTRY, INDEX)
            first = frame(PURPLE)
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            quiet()
            # Reflow must update link hit regions without fetching a new page.
            left, _, right, _ = bounds(first, PURPLE)
            xdo("windowsize", "--sync", window, "980", "740")
            index = frame(PURPLE, narrower_than=right - left - 40)
            if renderer_pid(broker) != worker:
                raise AssertionError("Reflow replaced the renderer")
            # The chapter prefix fits at full size, then wraps the anchor
            # to a new line. A click on its obsolete position must be inert.
            if bounds(index, NESTED)[1] <= bounds(first, NESTED)[3] - 3:
                raise AssertionError("Fixture did not wrap the article onto a new line")
            activate(first, NESTED)
            quiet()
            for blocked in (OTHER, SCRIPT):
                activate(index, blocked)
                quiet()
                frame(PURPLE)
            # The final URL after the redirect supplies the base directory.
            activate(index, NESTED)
            expect(ARTICLE)
            frame(BLUE)
            click(24, 89)  # Back replays the original request.
            expect(ENTRY, INDEX)
            frame(PURPLE)
            click(56, 89)  # Forward
            expect(ARTICLE)
            frame(BLUE)
            xdo("key", "ctrl+r")
            expect(ARTICLE)
            frame(GREEN)
            # A rolled-up panel has no viewport. A visit must reveal it
            # before requesting the new generation, even from the toolbar.
            click(806, 165)
            deadline = time.monotonic() + 8
            while bounds(ImageGrab.grab(bbox=(0, 0, 980, 740)).convert("RGB"), GREEN):
                if time.monotonic() >= deadline:
                    raise AssertionError("Panel did not roll up")
                time.sleep(0.08)
            click(24, 89)  # Reload must not create a second history entry.
            expect(ENTRY, INDEX)
            activate(frame(PURPLE), QUERY)
            expect(BRANCH)
            frame(ORANGE)
            click(56, 89)  # The new branch discarded the old forward entry.
            quiet()
            check_session(window)
            saved = (Path.home() / "Session.photon").read_bytes()
            if any(path.encode() in saved for path in (ENTRY, INDEX, ARTICLE, BRANCH, HELD)):
                raise AssertionError("Session exposed a link destination or navigation history")
            # Focus the reader on its non-interactive header, then use the
            # keyboard to follow the only link. Home must interrupt that GET.
            branch = frame(ORANGE)
            worker = renderer_pid(broker)
            activate(branch, ORANGE)
            xdo("key", "Tab", "Return")
            expect(HELD)
            if not site.pending.wait(3):
                raise AssertionError("Link load did not reach the pending response")
            xdo("key", "ctrl+h")
            if not site.cancelled.wait(4):
                raise AssertionError("Home left the link request open")
            shutdown(app, broker, worker)
            quiet()
        except BaseException:
            if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                ImageGrab.grab().save(Path(folder) / "links-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print("Photon link activation, redirect base, reflow, history, saved session and cancellation passed")


def run_in_xvfb():
    launcher = (Path(sys.argv[1]) if len(sys.argv) == 2 else ROOT) / "photon"
    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as site, socket.socket() as other:
        other.bind(("127.0.0.1", 0))
        other.listen()
        site.events = Queue()
        site.colors = iter([BLUE, BLUE, GREEN])
        site.pending = threading.Event()
        site.cancelled = threading.Event()
        thread = threading.Thread(target=site.serve_forever, daemon=True)
        thread.start()
        try:
            exercise(launcher, site, other)
        finally:
            site.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("loopback_links")
