# Copyright (C) MMVIII - MMXXVI Execute Software. All rights reserved.
# SPDX-License-Identifier: MIT
"""Operate the optical switch in a real Photon panel and inspect both output tracks."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from PIL import ImageGrab

from browser import ROOT, on_display, xdo
from document_panels import panel_broker, shutdown
from engine_worker import renderer_pid
from loopback_links import bounds


ROUTE, GATE = "#e3eaf5", "#ffc38e"
PANEL, MUTED = "#202837", "#ffb36b"
BEAMS = {"A": "#66dcbc", "B": "#b499fa", "off": "#364358"}


def matches(image, panel, path, muted):
    # Look at both rows independently. Switching while muted moves the amber
    # label without lighting a beam. Only Restore may light the new path.
    left, top, right, bottom = panel
    middle = (top + bottom) // 2
    for lane, start, end in (("A", top, middle), ("B", middle, bottom)):
        row = image.crop((left, start, right, end))
        beam = BEAMS[lane if path == lane and not muted else "off"]
        track = bounds(row, beam)
        if not track or track[2] - track[0] < row.width * 0.8 or track[3] - track[1] < 12:
            return False
        if bool(bounds(row, MUTED)) != (muted and path == lane):
            return False
    return True


def exercise(launcher, sample, scripts):
    command = [launcher, "panel", *(["--scripts"] if scripts else []), sample]
    shots = os.environ.get("PHOTON_PANEL_SHOTS")
    size = (1180, 780)

    def frame(path, muted=False, narrower_than=None, stable=0):
        deadline = time.monotonic() + 15
        until = time.monotonic() + stable
        while app.poll() is None and time.monotonic() < deadline:
            image = ImageGrab.grab(bbox=(0, 0, *size)).convert("RGB")
            panel = bounds(image, PANEL)
            if panel and matches(image, panel, path, muted):
                # A new beam can paint one frame before the old hover tint
                # clears. Wait for both button backgrounds before targeting.
                buttons = image.crop((panel[0], panel[3], panel[2], image.height))
                ready = bounds(buttons, ROUTE) and bounds(buttons, GATE)
                if ready and time.monotonic() >= until and (
                        narrower_than is None or panel[2] - panel[0] < narrower_than):
                    if shots:
                        suffix = "-muted" if muted else ""
                        if size[0] == 980:
                            suffix += "-narrow"
                        image.save(Path(shots) / f"signal-{path}{suffix}.png")
                    return image
            elif stable:
                raise AssertionError("An inert button changed the switch")
            time.sleep(0.08)
        raise AssertionError(f"Missing path {path}, muted={muted}, scripts={scripts}, exit={app.poll()}")

    def click(image, target):
        box = bounds(image, target)
        if not box:
            raise AssertionError(f"Missing target {target}")
        left, top, right, bottom = box
        xdo("mousemove", "--window", window, str((left + right) // 2), str((top + bottom) // 2),
            "click", "1", "mousemove", "--window", window, "40", "88")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=Path.home(), stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            first = frame("A" if scripts else "off")
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            if not scripts:
                click(first, ROUTE)
                click(first, GATE)
                frame("off", stable=0.5)
            else:
                click(first, ROUTE)
                click(frame("B"), GATE)
                click(frame("B", muted=True), ROUTE)
                frame("A", muted=True)
                left, _, right, _ = bounds(first, PANEL)
                size = (980, 740)
                xdo("windowsize", "--sync", window, *map(str, size))
                click(frame("A", muted=True, narrower_than=right - left - 40), GATE)
                click(frame("A"), GATE)
                click(frame("A", muted=True), ROUTE)
                click(frame("B", muted=True), GATE)
                # Start in the reader and exercise the first button by keyboard.
                click(frame("B"), PANEL)
                xdo("key", "Tab", "Return")
                frame("A")
                xdo("key", "space")
                frame("B")
            if renderer_pid(broker) != worker:
                raise AssertionError("The switch replaced its worker")
            if scripts:
                xdo("key", "ctrl+r")
                frame("A")
                fresh = renderer_pid(broker)
                if fresh == worker:
                    raise AssertionError("Restart reused the previous worker")
                worker = fresh
            shutdown(app, broker, worker)
        except BaseException:
            if shots:
                ImageGrab.grab().save(Path(shots) / "signal-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise


def run_in_xvfb():
    package = Path(sys.argv[1]) if len(sys.argv) == 2 else None
    launcher = (package or ROOT) / "photon"
    sample = (package or ROOT / "examples") / "signal.html"
    exercise(launcher, sample, False)
    exercise(launcher, sample, True)
    print("Photon optical switch, script opt-in, muted selection, reflow, keyboard and restart passed")


if __name__ == "__main__":
    on_display("condition_panels")
