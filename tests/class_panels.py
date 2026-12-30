# Copyright (C) MMVIII - MMXXVI Execute Software. All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise live CSS class changes and the appearing Show all control in Prism."""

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


CHART, BLOCKED = "#1c2434", "#364159"
SHORT, LONG, CLEAR = "#99d6ff", "#ffbf86", "#e3e8f4"
HEADINGS = {"all": "#b9c5da", "short": "#96dcff", "long": "#ffc989"}
BANDS = ("#b794ff", "#77a6ff", "#51d6f4", "#6ae1a9", "#fae278", "#ffab67", "#ff7886")


def matches(image, chart, mode):
    left, top, right, bottom = chart
    if not bounds(image.crop((left, top - 75, right, top)), HEADINGS[mode]):
        return False
    # Measure each band separately. A blocked wavelength still draws a dark
    # segment at the same position. Neither a blank chart nor text can pass.
    previous = -1
    for index, color in enumerate(BANDS):
        y = (top + bottom) // 2 + (index - 3) * 26
        row = image.crop((left, y - 10, right, y + 10))
        enabled = mode == "all" or (mode == "short") == (index < 4)
        part = bounds(row, color if enabled else BLOCKED)
        if not part or part[0] <= previous or part[2] - part[0] < row.width * 0.16:
            return False
        previous = part[0]
    return True


def exercise(launcher, sample, scripts):
    command = [launcher, "panel", *(["--scripts"] if scripts else []), sample]
    shots = os.environ.get("PHOTON_PANEL_SHOTS")
    size = (1180, 780)

    def frame(mode, narrower_than=None, stable=0):
        deadline = time.monotonic() + 15
        until = time.monotonic() + stable
        while app.poll() is None and time.monotonic() < deadline:
            image = ImageGrab.grab(bbox=(0, 0, *size)).convert("RGB")
            chart = bounds(image, CHART)
            # A cropped frame at the previous width can look like reflow.
            # Require the full right edge of the chart inside the new window.
            if chart and chart[2] < size[0] and matches(image, chart, mode):
                # Wait for the desktop and for the previous hover tint to clear.
                ready = bounds(image.crop((0, 28, size[0], 68)), "#242321")
                if (ready and bounds(image, SHORT) and bounds(image, LONG)
                        and bool(bounds(image, CLEAR)) == (mode != "all")
                        and (narrower_than is None or chart[2] - chart[0] < narrower_than)
                        and time.monotonic() >= until):
                    if shots:
                        name = mode if scripts else "off"
                        suffix = "-narrow" if size[0] == 980 else ""
                        image.save(Path(shots) / f"prism-{name}{suffix}.png")
                    return image
            elif stable:
                raise AssertionError("Script-free filter changed the spectrum")
            time.sleep(0.08)
        raise AssertionError(f"Missing {mode} spectrum, scripts={scripts}, exit={app.poll()}")

    def click(image, target):
        box = bounds(image, target)
        if not box:
            raise AssertionError(f"Missing control {target}")
        left, top, right, bottom = box
        xdo("mousemove", "--window", window, str((left + right) // 2), str((top + bottom) // 2),
            "click", "1", "mousemove", "--window", window, "40", "88")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=Path.home(), stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            first = frame("all")
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            click(first, SHORT)
            if scripts:
                click(frame("short"), LONG)
                click(frame("long"), CLEAR)
                click(frame("all"), CHART)
                # A newly visible button must also enter the keyboard order.
                xdo("key", "Tab", "Return")
                frame("short")
                xdo("key", "Tab", "space")
                frame("long")
                xdo("key", "Tab", "Return")
                click(frame("all"), SHORT)
                left, _, right, _ = bounds(frame("short"), CHART)
                size = (980, 740)
                xdo("windowsize", "--sync", window, *map(str, size))
                click(frame("short", narrower_than=right - left - 120), LONG)
                frame("long")
            else:
                click(first, LONG)
                frame("all", stable=0.5)
            if renderer_pid(broker) != worker:
                raise AssertionError("Filtering replaced the worker")
            if scripts:
                xdo("key", "ctrl+r")
                frame("all")
                fresh = renderer_pid(broker)
                if fresh == worker:
                    raise AssertionError("Restart reused the previous worker")
                worker = fresh
            shutdown(app, broker, worker)
        except BaseException:
            if shots:
                ImageGrab.grab().save(Path(shots) / "prism-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise


def run_in_xvfb():
    package = Path(sys.argv[1]) if len(sys.argv) == 2 else None
    launcher = (package or ROOT) / "photon"
    sample = (package or ROOT / "examples") / "prism.html"
    exercise(launcher, sample, False)
    exercise(launcher, sample, True)
    print("Photon Prism filters, class visibility, keyboard, reflow and restart passed")


if __name__ == "__main__":
    on_display("class_panels")
