# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise the real NIL canvas in a private X display with no website renderer."""

import os
from pathlib import Path
import subprocess
import sys
import time

from PIL import ImageChops, ImageGrab

from browser import ROOT, on_display, xdo
from engine import routes


def exercise(label, command, source):
    env = dict(os.environ, ALSA_CONFIG_PATH="/dev/null", LIBGL_ALWAYS_SOFTWARE="1",
               NILWEBVIEW_PROVIDER="/nonexistent/libnilwebview.so")
    with subprocess.Popen([*command, "preview", "--scripts", source], env=env) as app:
        try:
            win = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid), "--name", "^Photon")
            xdo("windowfocus", "--sync", win)

            def frame(width, height, ready):
                deadline = time.monotonic() + 16
                while time.monotonic() < deadline and app.poll() is None:
                    time.sleep(0.12)
                    screen = ImageGrab.grab(bbox=(0, 0, width, height)).convert("RGB")
                    if ready(screen):
                        return screen
                raise AssertionError(f"{label} failed to draw at {width} x {height}, exit={app.poll()}")

            # The violet bar is 57% of the content box, followed by a
            # darker track. This samples real pixels on each side of its end.
            violet = (181, 155, 253)
            track = (36, 41, 53)
            start = frame(800, 720, lambda img: img.getpixel((449, 210)) == violet
                          and img.getpixel((453, 210)) == track)
            if max(start.crop((30, 65, 720, 118)).getextrema()[0]) < 210:
                raise AssertionError(f"{label} missing heading glyphs")
            if path := os.environ.get("PHOTON_PREVIEW_SHOTS"):
                start.save(Path(path) / f"{label}.png")

            xdo("windowsize", "--sync", win, "420", "400")
            # A narrower page reflows the heading and wraps the paragraph.
            def resized(img):
                return any(img.getpixel((231, y)) == violet and img.getpixel((239, y)) == track
                           for y in range(235, 400, 4))

            narrow = frame(420, 400, resized)
            xdo("mousemove", "180", "200", "click", "5")
            frame(420, 400, lambda img: ImageChops.difference(narrow, img).getbbox() is not None)
            xdo("key", "End")
            frame(420, 400, lambda img: img.getpixel((40, 355)) == track
                  and img.getpixel((40, 385)) == (21, 24, 32) and not resized(img))
            xdo("key", "Home")
            frame(420, 400, lambda img: ImageChops.difference(narrow, img).getbbox() is None)
            xdo("key", "Escape")
            if app.wait(timeout=12) != 0:
                raise AssertionError(f"{label} returned {app.returncode}")
        finally:
            if app.poll() is None:
                app.kill()
    print(f"Photon {label} canvas, percentage layout, scroll and reflow passed", flush=True)


def run_in_xvfb():
    package = Path(sys.argv[1]) if len(sys.argv) == 2 else None
    source = (package or ROOT / "examples") / "spectrum.html"
    for label, command in routes(package):
        exercise(label, command, source)


if __name__ == "__main__":
    on_display("engine_preview")
