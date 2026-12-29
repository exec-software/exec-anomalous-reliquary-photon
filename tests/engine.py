# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Render local documents without a display server, browser provider or live profile."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / ".execute/djinn-void/engine"
SVG = "{http://www.w3.org/2000/svg}"

PAGE = """<!doctype html><html><head><title>Metadata</title>
<style>
  #report { color: #164; }
  .line { color: blue; background: #fee; padding: 8px; }
  p { color: red; margin: 0; }
</style></head><body>
<p id="report" class="line" style="font-size: 18px">Caf&#233; &amp; tea</p>
<p hidden>Hidden</p>
<script>
  const report = document.getElementById('report');
  let total = 2 + 5 * 8;
  report.textContent = report.textContent + ' for ' + total + ' guests <script>';
</script></body></html>""".encode()


def routes(package):
    if package:
        yield "package", [package.resolve() / "photon"]
        return
    runtime = ROOT / ".execute/djinn-runtime/nil-sdk"
    default = runtime if (runtime / "nilbuild").is_file() else runtime / "bin"
    sdk = Path(os.environ.get("NIL_SDK", default)).resolve()
    yield "VM", [sdk / "nilinterpreter", "--no-ai", "--strict-bounds", BUILD / "engine.nil", "--"]
    yield "native", [BUILD / "engine.native"]


def exercise(label, command, folder):
    env = dict(os.environ, HOME=str(folder), XDG_DATA_HOME=str(folder / "data"),
               XDG_STATE_HOME=str(folder / "state"), XDG_CONFIG_HOME=str(folder / "config"),
               XDG_CACHE_HOME=str(folder / "cache"), NILWEBVIEW_PROVIDER=str(folder / "absent.so"))
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR"):
        env.pop(key, None)
    page = folder / "local page.html"

    def run(source, *options, refuse=False):
        page.write_bytes(source)
        result = subprocess.run([*command, "render", *options, page.name], cwd=folder, env=env,
                                capture_output=True, timeout=30)
        if refuse:
            if result.returncode <= 0 or result.stdout or not result.stderr.strip():
                raise AssertionError(f"{label} expected a clean refusal for {options} and {source[:64]!r}, "
                                     f"got status {result.returncode}, {result.stdout[:120]!r}, "
                                     f"{result.stderr[:120]!r}")
        elif result.returncode:
            raise AssertionError(f"{label} failed to render {options}: {result.stderr[:500]!r}")
        return result.stdout

    def render(width, scripts):
        flags = ["--scripts"] if scripts else []
        output = run(PAGE, *flags, "--width", str(width))
        root = ElementTree.fromstring(output)
        if root.tag != SVG + "svg" or int(root.get("width")) != width:
            raise AssertionError(f"{label} wrong SVG viewport")
        for item in root.iter():
            if item.tag not in (SVG + "svg", SVG + "rect", SVG + "text"):
                raise AssertionError(f"{label} unexpected markup in static output: {item.tag}")
            if any(key.startswith("on") or key.endswith("href") for key in item.attrib):
                raise AssertionError(f"{label} active attribute in static output")
        runs = root.findall(SVG + "text")
        visible = " ".join(run.text or "" for run in runs)
        expected = "Café & tea" + (" for 42 guests <script>" if scripts else "")
        if visible != expected:
            raise AssertionError(f"{label} expected {expected!r}, saw {visible!r}")
        if any(run.get("fill") != "#116644" or run.get("font-size") != "18" for run in runs):
            raise AssertionError(f"{label} lost the ID selector or inline font size")
        if not any(rect.get("fill") == "#ffeeee" for rect in root.findall(SVG + "rect")):
            raise AssertionError(f"{label} missing class background")
        return output, int(root.get("height")), len({run.get("y") for run in runs})

    quiet = render(640, False)
    wide = render(640, True)
    narrow = render(160, True)
    if narrow[1] <= wide[1] or narrow[2] <= wide[2]:
        raise AssertionError(f"{label} shrinking the viewport did not reflow the text")

    # Even a successful first script must leave no partial output on a later error.
    run(PAGE + b"<script>while (true) {}</script>", "--scripts", refuse=True)
    run(b"<script src='other.js'></script>", "--scripts", refuse=True)
    run(b"<script></script>" * 9, "--scripts", refuse=True)
    for bad in (b"<p>before\x00after", b"<p>\xff", b"<!-- unfinished", b"<div>" * 49, b"x" * 65537):
        run(bad, refuse=True)
    for width in ("159", "2049", "320px"):
        run(PAGE, "--width", width, refuse=True)
    # Document line breaks and protocol punctuation are literal input.
    literal = run("<p>π|a&#127;b\r\n界</p>\n".encode())
    if "π|a\x7fb 界" not in literal.decode():
        raise AssertionError(f"{label} lost text at the worker boundary")
    if label != "VM":
        if run(b"\n" * 65536) != run(b""):
            raise AssertionError(f"{label} changed the empty layout at the file limit")

        # Desktop launches may have no inherited standard streams.
        def detached():
            for fd in (0, 1, 2):
                os.close(fd)

        subprocess.run([*command, "render", page.name], cwd=folder, env=env, timeout=15,
                       preexec_fn=detached, check=True)
    print(f"Photon {label} headless rendering, reflow, script policy and refusals passed", flush=True)
    return quiet[0], wide[0], narrow[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", type=Path, help="test an extracted Photon directory")
    results = []
    for label, command in routes(parser.parse_args().package):
        with tempfile.TemporaryDirectory(prefix="photon-engine-") as folder:
            results.append(exercise(label, command, Path(folder)))
    if len(results) == 2:
        if results[0] != results[1]:
            raise AssertionError("Strict VM and native renderings differ")
        print("Photon VM and native SVG outputs match byte for byte")


if __name__ == "__main__":
    main()
