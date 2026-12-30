# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise the native panel broker and isolated script worker without a display."""

import argparse
import os
from pathlib import Path
import socket
import subprocess
import time

from engine import BUILD


COUNTER = b"""<!doctype html><body>
<button id="x">Increment <strong style="background:#0ff">now</strong></button>
<div id="n">step0</div>
<script>
let n = 0;
const value = document.getElementById('n');
const x = document.getElementById('x');
x.addEventListener('click', () => {
    n = n + 1;
    value.textContent = 'step' + n;
});
</script></body>"""


def exercise(peer, replies):
    def read():
        line = replies.readline(524320)
        if not line.endswith(b"\n"):
            raise AssertionError("Missing or incomplete panel reply")
        return line[:-1]

    def expect(answer, request=None):
        if request is not None:
            peer.sendall(request + b"\n")
        actual = read()
        if actual != answer:
            raise AssertionError(f"Expected {answer!r}, received {actual[:100]!r}")

    def frame():
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            peer.sendall(b"poll\n")
            result = read()
            if result != b"-":
                return result
            time.sleep(0.01)
        raise AssertionError("Timed out waiting for a panel frame")

    def start(serial, page, scripts=1):
        peer.sendall(f"start {serial} {scripts} {len(page)} 640\n".encode() + page)

    def counter(serial, width, value):
        result = frame()
        if not result.startswith(f"{serial} {width} B1|".encode()) or f"|step{value}|".encode() not in result:
            raise AssertionError(f"Expected step {value} at {width}, got {result[:180]!r}")
        # The two text runs span an inline background rectangle. They
        # share one button and only the first run may select it.
        _, revision, count, first, group, second, other, paint, measured, *_ = result.split(b"|")
        if (count != b"2" or first != group or first != other or int(second) <= int(first) + 1
                or paint != b"P1" or int(measured) != width):
            raise AssertionError(f"Incorrect button map or painted width: {result[:100]!r}")
        return int(revision), int(first), int(second)

    expect(b"READY", b"hello")
    start(9, COUNTER)
    width = 640
    revision, op, second = counter(9, width, 0)
    expect(b"-", f"press 9 640 {revision} {second}".encode())
    expect(b"-", f"press 8 640 {revision} {op}".encode())
    expect(b"-", f"press 9 320 {revision} {op}".encode())
    for step in range(1, 21):
        # Queue the duplicate and both resizes before consuming the
        # acknowledgement. The click must survive at the newest width.
        pressed = f"press 9 {width} {revision} {op}\n".encode()
        width = 300 if width == 640 else 640
        peer.sendall(pressed * 2 + f"size 9 480\nsize 9 {width}\n".encode())
        expect(b"OK")
        expect(b"-")
        previous = revision
        revision, op, _ = counter(9, width, step)
        if revision <= previous:
            raise AssertionError("Reflow reused an old activation revision")
        expect(b"-", f"press 9 {width} {previous} {op}".encode())
    peer.sendall(b"close 9\n")
    expect(b"-", f"press 9 {width} {revision} {op}".encode())

    # The first listener mutates the DOM on both clicks. A second listener
    # fails only on the second click, before any intermediate paint is safe.
    failing = COUNTER.replace(b"</script>", b"""
        x.addEventListener('click', () => { const check = 1 / (2 - n); });
        </script>""")
    start(10, failing)
    for step in (0, 1):
        revision, op, _ = counter(10, 640, step)
        expect(b"OK", f"press 10 640 {revision} {op}".encode())
    if frame() != b"10 640 E1":
        raise AssertionError("A failed click published a partial frame")
    expect(b"-", f"press 10 640 {revision} {op}".encode())
    expect(b"-", b"poll")

    # Failure retires just the scripted panel. A normal file still paints
    # but never receives a script capability, even with identical markup.
    start(11, COUNTER, scripts=0)
    plain = frame()
    if not plain.startswith(b"11 640 P1|") or b"|step0|" not in plain:
        raise AssertionError(f"Expected inert file, received {plain[:100]!r}")
    expect(b"-", b"press 11 640 1 0")
    peer.sendall(b"close 11\n")

    # A hidden button loses its hit region. Revealing the same DOM node
    # restores its listener, but cannot revive a press from an older layout.
    start(12, b"""<style>.hidden { display:none }</style>
      <button id="show">Show</button><button id="hide" class="hidden">Hide</button>
      <p id="total">seen0</p><script>
      const hide = document.getElementById('hide');
      let n = 0;
      document.getElementById('show').addEventListener('click', () => {
        hide.classList.remove('hidden');
      });
      hide.addEventListener('click', () => {
        hide.classList.add('hidden');
        n = n + 1;
        document.getElementById('total').textContent = 'seen' + n;
      });
      </script>""")

    def controls(visible, total):
        reply = frame()
        header, version, count, *items = reply.split(b"|")
        expected = 2 if visible else 1
        if (header != b"12 640 B1" or int(count) != expected or items[2 * expected] != b"P1"
                or (b"|Hide|" in reply) != visible or f"|seen{total}|".encode() not in reply):
            raise AssertionError(f"Unexpected class-controlled frame {reply[:200]!r}")
        return b"press 12 640 " + version + b" ", items[:2 * expected:2]

    prefix, (show,) = controls(False, 0)
    for total in range(2):
        expect(b"OK", prefix + show)
        current, (_, hide) = controls(True, total)
        expect(b"OK", current + hide)
        prefix, (show,) = controls(False, total + 1)
        expect(b"-", current + hide)
        expect(b"-", prefix + hide)
    peer.sendall(b"close 12\n")

    # The button has no listeners of its own. Remove it in capture.
    # Bubbling must still reach the original ancestor, and the next
    # frame must have neither the old group nor a new activation.
    start(13, b"""<div id="group"><button><span>Run</span></button>
      <button disabled>Off</button><p>Plain</p></div><p id="out">Idle</p>
      <script>
      const group = document.getElementById('group');
      const out = document.getElementById('out');
      group.addEventListener('click', e => { group.textContent = 'Done'; }, true);
      group.addEventListener('click', e => { out.textContent = e.target.textContent + e.eventPhase; });
      </script>""")
    first = frame()
    if not first.startswith(b"13 640 B1|1|1|0|0|P1|") or b"|Off|" not in first or b"|Plain|" not in first:
        raise AssertionError(f"Unexpected delegated targets {first[:200]!r}")
    expect(b"-", b"press 13 640 1 1")
    expect(b"OK", b"press 13 640 1 0")
    last = frame()
    if not last.startswith(b"13 640 P1|") or b"|Done|" not in last or b"|Run3|" not in last:
        raise AssertionError(f"Lost click path after removal {last[:200]!r}")
    expect(b"-", b"press 13 640 1 0")
    expect(b"-", b"press 13 640 2 0")
    peer.sendall(b"close 13\n")

    # A late failure in an ancestor must discard even successful target writes.
    start(14, COUNTER.replace(b"<body>", b'<body id="parent">').replace(b"</script>", b"""
        document.getElementById('parent').addEventListener('click', () => { const x = 1 / 0; });
        </script>"""))
    revision, op, _ = counter(14, 640, 0)
    expect(b"OK", f"press 14 640 {revision} {op}".encode())
    if frame() != b"14 640 E1":
        raise AssertionError("Published a target mutation before the bubble listener failed")
    expect(b"-", f"press 14 640 {revision} {op}".encode())

    # At 48 levels, all 256 buttons can delegate to one element. The
    # 257th text run drops the whole map, never a partial strip of controls.
    for serial, count in ((15, 256), (16, 257)):
        start(serial, b'<div id="root">' + b'<div>' * 46 + b'<button>x</button>' * count
              + b'</div>' * 47 + b"""<script>const root = document.getElementById('root');
              root.addEventListener('click', e => { e.target.textContent = 'Y'; });</script>""")
        reply = frame()
        if count == 256:
            if not reply.startswith(b"15 640 B1|1|256|") or b"|255|255|P1|" not in reply:
                raise AssertionError("Missing delegated control at the map limit")
            expect(b"OK", b"press 15 640 1 255")
            updated = frame()
            if not updated.startswith(b"15 640 B1|2|256|") or not updated.endswith(b"|Y|"):
                raise AssertionError("The last delegated button missed its click")
        else:
            if not reply.startswith(b"16 640 P1|") or reply.count(b"|x|") != count:
                raise AssertionError("Expected intact paint with an over-limit button map")
            expect(b"-", b"press 16 640 1 0")
        peer.sendall(f"close {serial}\n".encode())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", type=Path, help="test an extracted Photon directory")
    package = parser.parse_args().package
    engine = package.resolve() / "lib/engine" if package else BUILD / "engine.native"
    peer, broker = socket.socketpair()
    with peer, broker, subprocess.Popen(
            [engine, "--panel-broker", str(os.getpid())], stdin=broker, stdout=broker,
            cwd="/", env={}) as process:
        broker.close()
        peer.settimeout(10)
        try:
            with peer.makefile("rb") as replies:
                exercise(peer, replies)
            peer.shutdown(socket.SHUT_WR)
            if process.wait(timeout=10):
                raise AssertionError("Panel broker failed during shutdown")
        finally:
            if process.poll() is None:
                process.kill()
    print("Photon broker click order, resize, refusal and failed delivery passed", flush=True)


if __name__ == "__main__":
    main()
