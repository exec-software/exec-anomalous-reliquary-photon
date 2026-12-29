# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Check new-panel link decisions with real WebKit gestures on a private display."""

from http.server import ThreadingHTTPServer
from queue import Empty, Queue
import subprocess
import sys
import tempfile
import threading
import time

from browser import Fixture, ROOT, on_display, routes, xdo


# A trusted decision row reduces the field height. Observe the resulting
# viewport changes, including when focus moves to a different panel.
SOURCE = b"""<style>
body { margin:0; display:grid; height:100vh; grid-template-columns:repeat(3,1fr);
       grid-template-rows:1fr 1fr }
form button { width:100%; height:100% }
</style>
<a id="link" target="_blank" href="/target?from=link">Another panel</a>
<button id="counter">Count</button>
<a id="ordinary" href="/source">Ordinary link</a>
<button id="popup">Script popup</button>
<form action="/submit" method="post" target="_blank"><button id="post" name="item" value="red">Submit</button></form>
<a id="unsupported" target="_blank" href="data:text/plain,notes">Inline document</a>
<script>
const path = location.pathname;
let clicks = 0, offers = 0, height = 0, steps = [];
for (const item of document.querySelectorAll('[id]'))
    item.onmouseenter = () => fetch('/over/' + item.id);
document.querySelector('#counter').onclick = () => fetch('/live' + path + '/' + (++clicks));
for (const name of ['popup', 'post', 'unsupported']) {
    document.getElementById(name).onclick = () => {
        height = innerHeight;
        steps = ['/unexpected-prompt'];
        if (name === 'popup') window.open('/script', '_blank');
        fetch('/clicked/' + name);
    };
}
if (path === '/source') {
    const ordinary = document.querySelector('#ordinary');
    ordinary.href = '/target?from=modified';
    ordinary.onmousedown = event => {
        height = innerHeight;
        steps = event.ctrlKey ? ['/prompt', '/dismissed'] : ['/prompt'];
    };
}
document.querySelector('#link').onclick = () => {
    height = innerHeight;
    steps = ['/prompt'];
    if (++offers === 1) {
        if (path === '/entry') steps.push('/dismissed');
        else steps.push('/hidden', '/returned');
    } else if (offers === 3) {
        steps.push('/dismissed');
    }
};
onresize = () => {
    if (!steps.length) return;
    const smaller = steps[0] !== '/dismissed' && steps[0] !== '/hidden';
    if ((smaller && innerHeight < height - 15) || (!smaller && innerHeight >= height))
        fetch(steps.shift());
};
</script>"""

TARGET = b"""<button style="position:fixed;inset:0;width:100%;height:100%"
onmouseenter="this.onmouseenter=null; fetch('/over/target')" onclick="fetch('/live/target')">Destination</button>
<script>if (window.opener) fetch('/unexpected-opener');</script>"""


class Site(Fixture):
    def do_GET(self):
        self.server.events.put(self.path)
        if self.path in ("/entry", "/source"):
            self.reply(SOURCE)
        elif self.path in ("/target?from=link", "/target?from=modified"):
            self.reply(TARGET)
        else:
            self.reply(None)


def exercise(edition, command, server):
    origin = f"http://127.0.0.1:{server.server_port}"
    seen = []

    def expect(path, pointer=None):
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline and app.poll() is None:
            if pointer:
                x, y = pointer
                xdo("mousemove", "--window", window, str(x), str(y))
                pointer = x ^ 1, y
            try:
                event = server.events.get(timeout=0.2)
            except Empty:
                continue
            seen.append(event)
            if event != path:
                raise AssertionError(f"{edition} expected {path}, saw {seen}")
            return
        raise AssertionError(f"{edition} waiting for {path}, exit={app.poll()}, saw {seen}")

    def quiet():
        try:
            event = server.events.get(timeout=1.1 if edition == "VM" else 0.5)
        except Empty:
            return
        raise AssertionError(f"{edition} unexpected {event}, saw {seen}")

    def click(name, x, y=320):
        # Wait for the actual button under the pointer before clicking.
        expect("/over/" + name, pointer=(x, y))
        xdo("click", "1", "mousemove", "--window", window, "440", "89")

    def request():
        click("link", 275)
        expect("/prompt")
        quiet()  # The destination is still awaiting a user decision.

    def check_and_close(count, source="link"):
        expect("/target?from=" + source)
        expect("/ready/target")
        click("target", 590, 340)
        expect("/live/target")
        xdo("key", "ctrl+w")
        click("counter", 580)
        expect(f"/live/source/{count}")
        xdo("key", "ctrl+shift+o")
        quiet()  # A completed decision cannot be reused.

    with tempfile.TemporaryFile() as log, subprocess.Popen(
            [*command, origin + "/entry"], cwd=ROOT, stdout=log, stderr=subprocess.STDOUT) as app:
        try:
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1", "--name", "^Photon$")
            xdo("windowfocus", "--sync", window, "mousemove", "--window", window, "440", "89")
            expect("/entry")
            expect("/ready/entry")

            # A script, a form targeting another window and an unsupported
            # URL must not produce a proposal or a fresh browser GET.
            for name, x in (("popup", 275), ("post", 580), ("unsupported", 900)):
                click(name, x, 565)
                expect("/clicked/" + name)
                quiet()
                xdo("key", "ctrl+shift+o")
                quiet()

            request()
            xdo("key", "Escape")
            expect("/dismissed")
            quiet()
            xdo("key", "ctrl+shift+o")
            quiet()

            # An ordinary same-panel navigation must retire a pending link.
            request()
            click("ordinary", 900)
            expect("/source")
            expect("/ready/source")
            quiet()
            xdo("key", "ctrl+shift+o")
            quiet()
            click("counter", 580)
            expect("/live/source/1")

            # Only the source panel can accept this link. The live counter
            # must survive the blank panel and every visit to the target.
            request()
            xdo("key", "ctrl+t")
            expect("/hidden")
            quiet()
            xdo("key", "ctrl+shift+o")
            quiet()
            xdo("key", "ctrl+w")
            expect("/returned")
            quiet()  # Wait for the shared toolbar to finish painting, too.
            xdo("key", "ctrl+shift+o")
            check_and_close(2)
            request()
            xdo("mousemove", "--window", window, "1030", "130", "click", "1")
            check_and_close(3)

            # Both modified gestures request a new panel on the ordinary
            # anchor that navigated in place on an unmodified left click.
            expect("/over/ordinary", pointer=(900, 320))
            xdo("keydown", "ctrl", "click", "1", "keyup", "ctrl",
                "mousemove", "--window", window, "440", "89")
            expect("/prompt")
            quiet()
            xdo("key", "Escape")
            expect("/dismissed")
            expect("/over/ordinary", pointer=(900, 320))
            xdo("click", "2", "mousemove", "--window", window, "440", "89")
            expect("/prompt")
            quiet()
            xdo("key", "ctrl+shift+o")
            check_and_close(4, "modified")

            # Submitting a malformed address replaces the old link offer
            # with a warning. Approval must no longer reach the destination.
            request()
            xdo("key", "ctrl+l")
            quiet()
            xdo("type", "--delay", "22", "https://")
            xdo("key", "Return")
            quiet()
            xdo("key", "ctrl+shift+o")
            quiet()
            xdo("key", "Escape")
            expect("/dismissed")
            click("counter", 580)
            expect("/live/source/5")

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
    print(f"Photon {edition} new-panel link decisions and source isolation passed", flush=True)


def run_in_xvfb():
    for edition, command in routes():
        with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
            server.events = Queue()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                exercise(edition, command, server)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    on_display("panel_links")
