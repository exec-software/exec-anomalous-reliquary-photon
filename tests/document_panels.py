# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Keep an independent WebKit page live while a local panel fails and restarts."""

from contextlib import suppress
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
from queue import Empty, Queue
import select
import signal
import subprocess
import sys
import tempfile
import threading
import time

from PIL import ImageGrab

from browser import Fixture, ROOT, on_display, xdo
from engine_worker import check_worker, renderer_pid


# The purple rectangle fills exactly half the document. Its gold text can
# only be visible if the opted-in script actually ran before layout.
DOCUMENT = """<!doctype html><style>
body { background:#17253a; color:#eff5ff; margin:0 }
#half { background:#50388a; width:50% }
#reading { color:#ffcf68; font-size:40px; font-weight:bold; padding:20px }
section { padding:20px }
h1 { margin:0 }
</style><body>
<div id="half"><div id="reading"></div></div>
<section><h1>Visible light</h1><p>Frequency at a wavelength of 600 nm.</p></section>
<script>
const reading = document.getElementById('reading');
reading.textContent = 300000 / 600 + ' THz';
</script></body>"""

# The second panel keeps its counter only in its live document. A reload
# would produce an unexpected request and start the count again at one.
COUNTER = b"""<style>
body { background:#164638; color:white; font:18px sans-serif; margin:30px }
</style><h1>Live counter</h1><p>Click anywhere to count.</p><output>0</output>
<script>
let count = 0, narrow = false;
addEventListener('click', () => {
    document.querySelector('output').textContent = ++count;
    fetch('/count/' + count);
    if (count === 2 || count === 4)
        addEventListener('blur', () => fetch('/left'), {once:true});
});
addEventListener('resize', () => {
    if (!narrow && count === 3 && innerWidth > 0 && innerWidth < 540) {
        narrow = true;
        fetch('/narrow');
    }
});
</script>"""


class Site(Fixture):
    def do_GET(self):
        self.server.events.put(self.path)
        self.reply(COUNTER if self.path == "/counter" else None)


def panel_broker(parent):
    # The single-threaded launcher creates the broker before execing GTK.
    children = Path(f"/proc/{parent}/task/{parent}/children")
    matches = []
    for pid in children.read_text().split():
        with suppress(FileNotFoundError):
            args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
            if args[1:3] == [b"--panel-broker", str(parent).encode()]:
                matches.append(int(pid))
    if len(matches) != 1:
        raise AssertionError(f"Expected one broker for Photon {parent}, got {matches}")
    return matches[0]


def interrupt(broker, pid, fault):
    # Pin the process identity before verifying the parent and kernel policy.
    descriptor = os.pidfd_open(pid)
    try:
        if renderer_pid(broker) != pid:
            raise AssertionError("The original document worker was replaced")
        check_worker(Path(f"/proc/{pid}"), broker)
        signal.pidfd_send_signal(descriptor, fault)
    finally:
        os.close(descriptor)


def save_session(window, source, website):
    # The fresh GTK profile defaults to Session.photon in the private HOME.
    path = Path.home() / "Session.photon"
    xdo("key", "ctrl+s")
    dialog = xdo("search", "--sync", "--onlyvisible", "--name",
                 "^Save session with page addresses$")
    xdo("windowfocus", "--sync", dialog, "sleep", "0.45", "key", "Return")
    deadline = time.monotonic() + 12
    while not path.is_file():
        if time.monotonic() >= deadline:
            raise AssertionError("Photon did not save the session")
        time.sleep(0.08)
    xdo("windowfocus", "--sync", window)
    contents = path.read_bytes()
    saved = json.loads(contents)
    panels = saved["desks"][0]["panels"]
    if len(panels) != 2 or {p["id"]: p["url"] for p in panels} != {1: "", 2: website}:
        raise AssertionError(f"Unexpected saved panel addresses: {panels}")
    fields = {"id", "x", "y", "w", "h", "folded", "url"}
    private = (source.name.encode(), str(source.parent).encode(), b"Visible light", b"300000")
    if any(set(p) != fields for p in panels) or any(value in contents for value in private):
        raise AssertionError("The session exposed local document data")


def shutdown(app, broker, worker):
    descriptor = os.pidfd_open(broker)
    try:
        xdo("key", "ctrl+q")
        if app.wait(timeout=20) != 0:
            raise AssertionError(f"Photon exited with {app.returncode}")
        # The broker observes EOF at UI exit and reaps the worker itself.
        poll = select.poll()
        poll.register(descriptor, select.POLLIN)
        if not poll.poll(5000) or Path(f"/proc/{worker}").exists():
            raise AssertionError(f"Photon left broker {broker} or renderer {worker} behind")
    finally:
        os.close(descriptor)


def exercise(launcher, server, *, scripts):
    source = Path(os.environ["HOME"]) / "Local document.html"
    source.write_text(DOCUMENT)
    command = [launcher, "panel", *(["--scripts"] if scripts else []), source.name]
    purple, paper, gold = (80, 56, 138), (23, 37, 58), (255, 207, 104)

    def expect(expected):
        try:
            event = server.events.get(timeout=20)
        except Empty:
            raise AssertionError(f"Waiting for {expected}, exit={app.poll()}") from None
        if event != expected:
            raise AssertionError(f"Expected {expected}, received {event}")

    def pixels(label, ready):
        deadline = time.monotonic() + 20
        while app.poll() is None and time.monotonic() < deadline:
            image = ImageGrab.grab(bbox=(0, 0, 1180, 780)).convert("RGB")
            if ready(image):
                if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                    image.save(Path(folder) / f"{label}.png")
                return
            time.sleep(0.1)
        raise AssertionError(f"Missing panel state {label}, exit={app.poll()}")

    def pixel_count(image, color, box):
        crop = image.crop(box)
        return sum(n for n, rgb in crop.getcolors(crop.width * crop.height) if rgb == color)

    def rendered(image, left, width):
        # Sample both sides of the percentage boundary, then check for
        # glyphs. The starting desktop and the paired panels differ in size.
        middle = left + width // 2
        ink = pixel_count(image, gold, (left, 135, middle, 300))
        return ((ink > 100 if scripts else ink == 0)
                and any(image.getpixel((middle - 15, y)) == purple
                        and image.getpixel((middle + 15, y)) == paper
                        for y in range(150, 260, 5)))

    def click(count):
        xdo("mousemove", "--window", window, "805", "340", "click", "1")
        expect(f"/count/{count}")

    def recover(pid, width, label):
        # Wait for both the retired worker and the visible Restart button.
        pixels(label, lambda image: not Path(f"/proc/{pid}").exists()
               and pixel_count(image, (225, 222, 217), (190, 400, 410, 580)) > 1200)
        xdo("key", "ctrl+F6")
        expect("/left")
        xdo("key", "ctrl+r")
        pixels(label + "-restored", lambda image: rendered(image, 3, width))
        replacement = renderer_pid(broker)
        if replacement == pid:
            raise AssertionError("Restart did not replace the retired renderer")
        return replacement

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=source.parent, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            pixels("local" if scripts else "scripts-off", lambda image: rendered(image, 121, 938))
            # Worker replacement must reuse the approved bytes, even without the file.
            source.unlink()
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            if not scripts:
                check_worker(Path(f"/proc/{worker}"), broker)
                xdo("key", "ctrl+h")
                pixels("home", lambda image: not Path(f"/proc/{worker}").exists()
                       and image.getpixel((490, 205)) != purple)
                shutdown(app, broker, worker)
                return
            xdo("key", "ctrl+t")
            pixels("second", lambda image: image.getpixel((490, 245)) != purple)
            xdo("click", "1", "key", "ctrl+a")
            website = f"http://127.0.0.1:{server.server_port}/counter"
            xdo("type", "--delay", "20", website)
            xdo("key", "Return")
            expect("/counter")
            expect("/ready/counter")
            xdo("key", "ctrl+shift+s")
            pixels("paired", lambda image: rendered(image, 3, 584))
            click(1)

            interrupt(broker, worker, signal.SIGKILL)
            click(2)
            worker = recover(worker, 584, "terminated")
            save_session(window, source, website)
            click(3)

            # A synchronous wait for the new width would block input to
            # the website until the stopped worker had already timed out.
            interrupt(broker, worker, signal.SIGSTOP)
            xdo("windowsize", "--sync", window, "980", "740")
            expect("/narrow")
            click(4)
            if not Path(f"/proc/{worker}").exists():
                raise AssertionError("The interface waited for the stalled renderer")
            worker = recover(worker, 484, "stalled")
            check_worker(Path(f"/proc/{worker}"), broker)
            shutdown(app, broker, worker)
        except BaseException:
            if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                ImageGrab.grab().save(Path(folder) / "failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print("Photon script opt-in, Home, save, reflow, restart and live web panel passed", flush=True)


def run_in_xvfb():
    launcher = (Path(sys.argv[1]) if len(sys.argv) == 2 else ROOT) / "photon"
    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            exercise(launcher, server, scripts=False)
            exercise(launcher, server, scripts=True)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("document_panels")
