# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Opt-in Xvfb check for twelve live web panels on both built Linux routes."""

from http.server import ThreadingHTTPServer
import math
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time

from browser import ROOT, Fixture, PAGES, on_display, routes, xdo


LIMIT = 12

# Click counters belong to the live document. Reloading an evicted panel or
# showing a different WebView at the same coordinates cannot pass this check.
PAGE = b"""<script>
let hits = 0;
addEventListener('mousemove', () => fetch('/over' + location.pathname), {once:true});
addEventListener('keydown', event => {
    if (event.key === 'm') fetch('/key' + location.pathname);
});
addEventListener('click', () => {
    fetch('/live' + location.pathname + '/' + (++hits));
    if (hits === 2 && location.pathname === '/p12') {
        addEventListener('focus', () => fetch('/return/p12'), {once:true});
    }
    if (hits === 1 && Number(location.pathname.slice(2)) < 12) {
        addEventListener('blur', () => fetch('/left' + location.pathname), {once:true});
    }
});
if (location.pathname === '/p1') {
    document.addEventListener('visibilitychange', () => {
        if (hits !== 2) return;
        fetch(document.hidden ? '/away' : '/shown');
        if (!document.hidden) {
            addEventListener('mousemove', () => fetch('/interactive'), {once:true});
        }
    });
    addEventListener('resize', function tiled() {
        if (innerWidth < 400) {
            removeEventListener('resize', tiled);
            fetch('/tiled');
        }
    });
}
</script>"""


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    args = [*command, origin + "/p1"]
    seen = []

    def expect(path, *, pointer=None):
        deadline = time.monotonic() + 45
        while app.poll() is None and time.monotonic() < deadline:
            if pointer:
                x, y = pointer
                xdo("mousemove", "--window", window, str(x), str(y))
                pointer = (x ^ 1, y)
            try:
                actual = server.events.get(timeout=0.2)
            except Empty:
                continue
            seen.append(actual)
            if actual != path:
                raise AssertionError(f"{edition} expected {path}, saw {seen}")
            return
        raise AssertionError(f"{edition} waiting for {path}, exit={app.poll()}, saw {seen}")

    def open_panel(index):
        path = f"/p{index}"
        if index != 1:
            if index <= LIMIT:
                xdo("key", "ctrl+t")
                expect(f"/left/p{index - 1}")
            else:
                # Creating a workspace hides the old field. A successful
                # navigation here requires a free slot in the global budget.
                xdo("key", "ctrl+n")
                expect("/away")
                # The old page hides before the other eleven views finish
                # switching. Allow the new workspace to present its input.
                time.sleep(4)
            # Ctrl+T already asks for address focus. Give WebKit time to
            # finish processing that change, then type directly in the bar.
            xdo("sleep", "2" if index >= 9 else "1", "mousemove", "--window", window,
                "440", "89", "click", "1", "key", "ctrl+a")
            xdo("type", "--delay", "20", origin + path)
            xdo("key", "Return")
        expect(path)
        expect("/ready" + path)
        expect("/over" + path, pointer=(590, 430))
        xdo("click", "1")
        expect("/live" + path + "/1")
        xdo("mousemove", "--window", window, "440", "89")

    def tile_center(index):
        # Tile fills a 1180 x 641 field below the GTK menu and control rows.
        columns = math.ceil(math.sqrt(LIMIT))
        rows = math.ceil(LIMIT / columns)
        row, column = divmod(index - 1, columns)
        width = min(columns, LIMIT - row * columns)
        x = int(1180 * (column + 0.5) / width)
        y = 111 + int(641 * (row + 0.5) / rows)
        return x, y

    def click_tile(index, count):
        x, y = tile_center(index)
        xdo("mousemove", "--window", window, str(x), str(y), "click", "1")
        expect(f"/live/p{index}/{count}")

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1",
                         "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            for index in range(1, LIMIT + 1):
                open_panel(index)
                if index % 4 == 0:
                    print(f"Photon {edition} loaded and clicked {index} panels", flush=True)

            # A bookmark opened beside the last panel must also respect
            # the global limit. Any fallback visit resets that page and
            # sends a request before the grid check.
            xdo("key", "ctrl+d", "sleep", "1.3", "key", "Return", "sleep", "1.3",
                "key", "ctrl+b", "sleep", "1.3", "key", "shift+Return", "sleep", "0.7",
                "key", "Escape", "sleep", "1.3")

            # An extra blank panel would change the grid, losing the expected
            # hit targets. Verify the original DOM of every page, in order.
            xdo("key", "ctrl+t", "sleep", "0.4", "key", "ctrl+alt+g", "sleep", "1.25")
            expect("/tiled")
            for index in range(1, LIMIT + 1):
                click_tile(index, 2)

            # Close the penultimate tile and fill its slot with Home. At
            # capacity Reopen must leave the original last page untouched.
            # Send New immediately as the focused WebView is being removed.
            click_tile(LIMIT - 1, 3)
            xdo("mousemove", "--window", window, "440", "89", "key", "ctrl+w",
                "key", "ctrl+t", "sleep", "2", "key", "ctrl+shift+F6")
            # Only a new Home panel has p12 as its predecessor. If GTK
            # lost New during teardown, cycling would select p10 instead.
            # Wait for WebKit to receive focus before sending a real key.
            expect(f"/return/p{LIMIT}")
            xdo("key", "m")
            expect(f"/key/p{LIMIT}")
            xdo("key", "ctrl+shift+t", "sleep", "1.25")
            click_tile(LIMIT, 3)

            # Cycle from the last web page to the newer blank. Closing Home
            # must not replace the entry that the first Reopen refused.
            xdo("mousemove", "--window", window, "440", "89", "key", "ctrl+F6",
                "key", "ctrl+w", "key", "ctrl+shift+t")
            restored = f"/p{LIMIT - 1}"
            expect(restored)
            expect("/ready" + restored)
            expect("/over" + restored, pointer=tile_center(LIMIT - 1))
            click_tile(LIMIT - 1, 1)

            # A fresh panel ID puts this page after p12 on the rail. Its
            # predecessor would be p10 if the old ID had been reused.
            xdo("key", "ctrl+shift+F6")
            expect("/left" + restored)
            xdo("key", "m")
            expect(f"/key/p{LIMIT}")

            # Release a slot, fill it with a distinct page, and make sure
            # the oldest page has survived both the refusal and replacement.
            # Close and New workspace use the same ordered host event queue.
            # A caption click would race the keyboard shortcut on a busy VM.
            xdo("mousemove", "--window", window, "440", "89", "key", "ctrl+w", "sleep", "2")
            open_panel(LIMIT + 1)
            xdo("key", "alt+1")
            expect("/shown")
            # Visibility changes before the child starts receiving input.
            expect("/interactive", pointer=(147, 217))
            click_tile(1, 3)
            xdo("key", "ctrl+q")
            if app.wait(timeout=30) != 0:
                raise AssertionError(f"{edition} exited with {app.returncode}")
            if not server.events.empty():
                raise AssertionError(f"{edition} unexpected request {server.events.get_nowait()}")
        except BaseException:
            if app.poll() is None:
                app.kill()
                app.wait()
            log.seek(0)
            sys.stderr.write(log.read().decode(errors="replace"))
            raise
    print(f"Photon {edition} passed: {LIMIT} live panels, overflow refused, panel reopened, slot reused", flush=True)


def run_in_xvfb():
    PAGES.update({f"/p{i}": PAGE for i in range(1, LIMIT + 2)})
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for edition, command in routes():
                exercise(edition, command, server)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    on_display("capacity")
