# Copyright (C) MMVIII - MMXXVI Execute Software. All rights reserved.
# SPDX-License-Identifier: MIT
"""Watch the three phases of a real click and activate a delegated button."""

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


TRACE, DIM = "#1b2334", "#2a354b"
SEND, ABSORB, RESET = "#96eacf", "#ffca92", "#e3e8f4"
# Heading ink followed by the capture, target and bubble backgrounds.
STATES = {
    "off": ("#b9c5da", DIM, DIM, DIM),
    "ready": ("#a8d8ff", DIM, DIM, DIM),
    "sent": ("#88e8c4", "#93cdff", "#c5aeff", "#78dfbd"),
    "held": ("#ffc68b", "#93cdff", "#ffbf81", DIM),
}


def matches(image, trace, state):
    left, top, right, bottom = trace
    # During resize, GTK can clip the old frame at the panel boundary.
    # Require the dark page padding beyond the right edge of the trace.
    if right + 10 >= image.width or image.getpixel((right + 10, top + 10)) != (18, 22, 34):
        return False
    heading, *rows = STATES[state]
    if not bounds(image.crop((left, top - 70, right, top)), heading):
        return False
    # An absorbed pulse still visits capture. Require a full dark last
    # row so a missing or clipped return path cannot look like a stop.
    for index, color in enumerate(rows):
        y = top + (2 * index + 1) * (bottom - top) // 6
        band = bounds(image.crop((left, y - 8, right, y + 8)), color)
        if not band or band[2] - band[0] < (right - left) * 0.85:
            return False
    return True


def exercise(launcher, sample, scripts):
    command = [launcher, "panel", *(["--scripts"] if scripts else []), sample]
    shots = os.environ.get("PHOTON_PANEL_SHOTS")
    size = (1180, 780)

    def frame(state, narrower_than=None, stable=0):
        deadline = time.monotonic() + 15
        until = time.monotonic() + stable
        while app.poll() is None and time.monotonic() < deadline:
            image = ImageGrab.grab(bbox=(0, 0, *size)).convert("RGB")
            trace = bounds(image, TRACE)
            if trace and matches(image, trace, state):
                controls = image.crop((trace[0], trace[3], trace[2], size[1]))
                if (all(bounds(controls, c) for c in (SEND, ABSORB, RESET))
                        and (narrower_than is None or trace[2] - trace[0] < narrower_than)
                        and time.monotonic() >= until):
                    if shots:
                        suffix = "-narrow" if size[0] == 980 else ""
                        image.save(Path(shots) / f"relay-{state}{suffix}.png")
                    return image
            elif stable:
                raise AssertionError("A click changed the trace with scripts off")
            time.sleep(0.08)
        raise AssertionError(f"Missing {state} trace, scripts={scripts}, exit={app.poll()}")

    def click(image, color):
        left, top, right, bottom = bounds(image, color)
        xdo("mousemove", "--window", window, str((left + right) // 2), str((top + bottom) // 2),
            "click", "1", "mousemove", "--window", window, "40", "88")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=Path.home(), stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            first = frame("ready" if scripts else "off")
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            click(first, SEND)
            if scripts:
                click(frame("sent"), ABSORB)
                click(frame("held"), RESET)
                # Only the parent listens for Reset. It must be tabbable.
                click(frame("ready"), TRACE)
                xdo("key", "Tab", "Return")
                frame("sent")
                xdo("key", "Tab", "space")
                frame("held")
                xdo("key", "Tab", "Return")
                click(frame("ready"), ABSORB)
                left, _, right, _ = bounds(frame("held"), TRACE)
                size = (980, 740)
                xdo("windowsize", "--sync", window, *map(str, size))
                click(frame("held", narrower_than=right - left - 120), SEND)
                frame("sent")
            else:
                click(first, ABSORB)
                frame("off", stable=0.5)
            if renderer_pid(broker) != worker:
                raise AssertionError("Dispatch or resize replaced the worker")
            if scripts:
                xdo("key", "ctrl+r")
                frame("ready")
                fresh = renderer_pid(broker)
                if fresh == worker:
                    raise AssertionError("Restart reused the old worker")
                worker = fresh
            shutdown(app, broker, worker)
        except BaseException:
            if shots:
                ImageGrab.grab().save(Path(shots) / "relay-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise


def run_in_xvfb():
    package = Path(sys.argv[1]) if len(sys.argv) == 2 else None
    launcher = (package or ROOT) / "photon"
    sample = (package or ROOT / "examples") / "relay.html"
    exercise(launcher, sample, False)
    exercise(launcher, sample, True)
    print("Photon Relay capture, target, bubbling, stop, delegated reset, keyboard and restart passed")


if __name__ == "__main__":
    on_display("relay_panels")
