# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Verify a live DOM counter through the actual local panel and confined worker."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from PIL import ImageGrab

from browser import ROOT, on_display, xdo
from document_panels import panel_broker, shutdown
from engine_worker import check_worker, renderer_pid
from loopback_links import bounds


HEADER, DISABLED, ADVANCE = "#654ab5", "#d4b6ff", "#79f4c2"
OUTPUT = "#132848"
DIGITS = [f"#13285{i}" for i in range(6)]
REFERENCES = " ".join(f'<span style="background:{color}">{n}</span>'
                      for n, color in enumerate(DIGITS))
DOCUMENT = f"""<!doctype html><style>
body {{ background:#122133; color:#fff; font-size:32px; margin:0 }}
section {{ padding:12px }}
header {{ background:{HEADER}; width:50% }}
button {{ color:#102439 }}
#frozen {{ background:{DISABLED} }}
#advance {{ background:{ADVANCE} }}
#output {{ background:{OUTPUT} }}
</style><body>
<header>Counter</header>
<section><span id="output">0</span></section>
<section><button id="frozen" disabled>Disabled</button></section>
<section><button id="advance"><strong>Advance</strong></button></section>
<section>{REFERENCES}</section>
<script>
const output = document.getElementById('output');
let count = 1;
output.textContent = count;
document.getElementById('frozen').addEventListener('click', () => {{
    output.textContent = 9;
}});
document.getElementById('advance').addEventListener('click', () => {{
    count = count + 1;
    output.textContent = count;
}});
</script></body>"""


def glyph(image, color):
    # The specimen strip and output share an ink and background red channel.
    # Compare their rendered glyphs without relying on a particular font build.
    box = bounds(image, color)
    if not box:
        return None
    crop = image.crop(box).getchannel("R")
    return crop.size, crop.tobytes()


def exercise(launcher, scripts):
    source = Path.home() / "Event counter.html"
    source.write_text(DOCUMENT)
    command = [launcher, "panel", *(["--scripts"] if scripts else []), source.name]
    samples = []

    def frame(expected, *, narrower_than=None, stable=0):
        deadline = time.monotonic() + 15
        until = time.monotonic() + stable
        while app.poll() is None and time.monotonic() < deadline:
            image = ImageGrab.grab(bbox=(0, 0, 1180, 780)).convert("RGB")
            header = bounds(image, HEADER)
            if header and not samples:
                samples.extend(glyph(image, color) for color in DIGITS)
                if None in samples or len(set(samples)) != len(DIGITS):
                    raise AssertionError("Missing or ambiguous reference digits")
            if header and glyph(image, OUTPUT) == samples[expected]:
                if time.monotonic() >= until and (
                        narrower_than is None or header[2] - header[0] < narrower_than):
                    if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                        image.save(Path(folder) / f"event-{expected}.png")
                    return image
            elif stable:
                raise AssertionError("An inactive button changed the counter")
            time.sleep(0.08)
        raise AssertionError(f"Missing counter {expected} with scripts={scripts}, exit={app.poll()}")

    def click(image, color):
        box = bounds(image, color)
        if not box:
            raise AssertionError(f"Missing target {color}")
        left, top, right, bottom = box
        xdo("mousemove", "--window", window, str((left + right) // 2),
            str((top + bottom) // 2), "click", "1", "mousemove", "--window", window, "440", "89")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            command, cwd=source.parent, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window)
            first = frame(int(scripts))
            broker = panel_broker(app.pid)
            worker = renderer_pid(broker)
            check_worker(Path(f"/proc/{worker}"), broker)
            source.unlink()  # Restart must use the approved snapshot.
            if not scripts:
                click(first, ADVANCE)
                frame(0, stable=0.5)
                shutdown(app, broker, worker)
                return

            click(first, DISABLED)
            frame(1, stable=0.5)
            click(first, ADVANCE)
            frame(2)
            # The first click can leave a hover tint on the same target.
            click(first, ADVANCE)
            frame(3)
            left, _, right, _ = bounds(first, HEADER)
            xdo("windowsize", "--sync", window, "980", "740")
            narrow = frame(3, narrower_than=right - left - 40)
            # Start in the reader. Tab must skip the disabled control.
            click(narrow, HEADER)
            xdo("key", "Tab", "Return")
            frame(4)
            # Repainting the counter must preserve the button's focus.
            xdo("key", "Return")
            frame(5)
            if renderer_pid(broker) != worker:
                raise AssertionError("A click or reflow replaced the document worker")
            xdo("key", "ctrl+r")
            frame(1)
            fresh = renderer_pid(broker)
            if fresh == worker:
                raise AssertionError("Restart reused the previous document worker")
            check_worker(Path(f"/proc/{fresh}"), broker)
            shutdown(app, broker, fresh)
        except BaseException:
            if folder := os.environ.get("PHOTON_PANEL_SHOTS"):
                ImageGrab.grab().save(Path(folder) / "event-failure.png")
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise


def run_in_xvfb():
    launcher = (Path(sys.argv[1]) if len(sys.argv) == 2 else ROOT) / "photon"
    exercise(launcher, False)
    exercise(launcher, True)
    print("Photon DOM button clicks, keyboard, script policy, state, reflow and restart passed")


if __name__ == "__main__":
    on_display("event_panels")
