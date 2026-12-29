# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Reopen real WebKit panels on their original desk via the Linux keyboard shortcut."""

from http.server import ThreadingHTTPServer
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time

from browser import Fixture, ROOT, on_display, routes, xdo


# A click at the same window coordinate measures both the free rectangle
# and a counter that belongs to this document alone. Only the anchor stays live.
PAGE = b"""<button style="position:fixed;left:10%;top:10%;width:32%;height:50%">Probe</button>
<script>
const path = location.pathname, button = document.querySelector('button');
let count = 0;
button.onmouseenter = () => fetch('/over' + path);
button.onclick = e => fetch('/hit' + path + '/' + (++count) + '/' +
    [e.clientX, e.clientY, innerWidth, innerHeight].join(','));
if (path === '/anchor') document.onvisibilitychange = () => {
    if (count) fetch(document.hidden ? '/away' : '/shown');
};
</script>"""


FORM = b"""<form action="/second" method="post">
<button name="sheet" value="blue" onmouseenter="fetch('/over/form')"
    style="position:fixed;right:10%;top:10%;width:32%;height:50%">Submit</button></form>"""


class Site(Fixture):
    def do_GET(self):
        if self.path != "/favicon.ico":
            self.server.events.put(self.path)
        if self.path == "/form":
            self.reply(FORM)
        else:
            self.reply(PAGE if self.path in ("/anchor", "/first", "/second") else None)

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode("ascii")
        self.server.events.put(f"POST {self.path} {body}")
        self.reply(PAGE)


def exercise(edition, command, server, confirm):
    origin = f"http://127.0.0.1:{server.server_port}"
    settle = 1.4 if edition == "VM" else 0.6
    args = [*command, *(["--confirm"] if confirm else []), origin + "/anchor"]
    edition += " --confirm" if confirm else " default"
    seen = []

    def receive(timeout=20):
        try:
            event = server.events.get(timeout=timeout)
        except Empty:
            return None
        seen.append(event)
        return event

    def expect(*events):
        pending = list(events)
        while pending:
            event = receive()
            if event not in pending:
                raise AssertionError(f"{edition} expected {pending}, got {event}, saw {seen}")
            pending.remove(event)

    def quiet():
        if receive(settle) is not None:
            raise AssertionError(f"{edition} unexpected request, saw {seen}")

    def visit(key, path):
        xdo("key", key)
        if key == "ctrl+n":
            expect("/away")
        quiet()  # Let the trusted address input take focus.
        xdo("type", "--delay", "18", origin + path)
        xdo("key", "Return")
        expect(path, "/ready" + path)

    def click(path, target):
        # A load can finish a little before GTK reveals the new view.
        deadline = time.monotonic() + 20
        x = target
        while True:
            xdo("mousemove", "--window", window, str(x), "340")
            event = receive(0.2)
            if event == "/over" + path:
                break
            if event or time.monotonic() > deadline:
                raise AssertionError(f"{edition} could not reach {path}, saw {seen}")
            x ^= 1
        xdo("mousemove", "--window", window, str(target), "340", "click", "1")

    def probe(path, count=1):
        click(path, 380)
        event = receive()
        prefix = f"/hit{path}/{count}/"
        if not event or not event.startswith(prefix):
            raise AssertionError(f"{edition} expected {prefix}, saw {seen}")
        xdo("mousemove", "--window", window, "440", "89")
        return event[len(prefix):]

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1", "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            expect("/anchor", "/ready/anchor")
            probe("/anchor")
            visit("ctrl+n", "/first")
            first = probe("/first")
            if confirm:
                visit("ctrl+t", "/second")
            else:
                # Reopening the result later must request /second without
                # resending the form or navigating back to its source.
                visit("ctrl+t", "/form")
                click("/form", 740)
                expect("POST /second sheet=blue", "/ready/second")
            second = probe("/second")

            # The first panel's close button remains exposed above the cascade.
            xdo("mousemove", "--window", window, "1045", "167", "click", "1")
            quiet()
            xdo("key", "ctrl+w", "sleep", str(settle), "key", "alt+1")
            expect("/shown")
            xdo("key", "ctrl+t", "sleep", str(settle), "key", "ctrl+w")  # Empty start page.
            quiet()
            xdo("key", "ctrl+e")
            expect("/away")
            xdo("key", "ctrl+shift+t")
            quiet()  # No visits while the overview owns the keyboard.
            xdo("key", "Escape")
            expect("/shown")

            xdo("key", "ctrl+shift+t")
            expect("/away", "/second", "/ready/second")
            if probe("/second") != second:
                raise AssertionError(f"{edition} lost the cascaded panel's position or size")
            xdo("key", "ctrl+shift+t")
            expect("/first", "/ready/first")
            if probe("/first") != first:
                raise AssertionError(f"{edition} lost the first panel's position or size")
            xdo("key", "ctrl+shift+t")
            quiet()  # Both entries have been consumed.
            xdo("key", "alt+1")
            expect("/shown")
            probe("/anchor", 2)
            xdo("key", "alt+2")
            expect("/away")
            probe("/first", 2)
            xdo("key", "ctrl+q")
            if app.wait(timeout=15) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print(f"Photon {edition} passed reverse-order reopening and original panel placement", flush=True)


def run_in_xvfb():
    for edition, command in routes():
        for confirm in (False, True):
            with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
                server.events = Queue()
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    exercise(edition, command, server, confirm)
                finally:
                    server.shutdown()
                    thread.join()


if __name__ == "__main__":
    on_display("reopen")
