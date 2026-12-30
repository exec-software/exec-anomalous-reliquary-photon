# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Launch a temporary loopback preview. All swatches are served from memory."""

from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import threading

COLORS = (("Apricot", "ffae75"), ("Lagoon", "65dfd4"), ("Iris", "b9a5ff"), ("Rose", "ff94ad"))


SWATCHES = {f"/swatch?color={name.lower()}": (name, code) for name, code in COLORS}


def document(number, selection):
    name, code = selection or COLORS[(number - 1) % len(COLORS)]
    choices = "  ·  ".join(
        f'<a href="?color={label.lower()}" style="color:#{hexcode}">{label}</a>'
        for label, hexcode in COLORS)
    hint = ("Use Back and Forward to revisit a swatch. Reload requests this color again."
            if selection else "Choose a swatch or press Ctrl+R for the next color from the server.")
    red, green, blue = bytes.fromhex(code)
    bands = "".join(
        f'<div style="background:#{code};width:{width}%;padding:4px"></div><div class="space"></div>'
        for width in (100, 80, 58, 36, 18))
    return f"""<!doctype html>
<html lang="en"><head><title>Color in transit</title>
<style>
  body {{ background:#151820; color:#f9f7ee; margin:0; padding:32px }}
  .label {{ font-size:14px; font-weight:bold; color:#{code} }}
  .gap {{ padding:10px }}
  .space {{ padding:2px }}
  .card {{ padding:24px; background:#{code}; color:#161924 }}
  .value {{ font-size:18px; font-weight:bold }}
  h1 {{ font-size:40px; margin:0 }}
  a {{ font-size:20px; font-weight:bold }}
  p {{ font-size:18px; color:#c7cdd9; margin:0 }}
</style></head>
<body>
  <div class="label">PHOTON  /  FIELD NOTES  04</div>
  <div class="gap"></div>
  <h1>Color in transit</h1>
  <div class="gap"></div>
  <div class="card">
    <div class="value">Response {number:02}</div>
    <h1>{name}</h1>
    <div class="space"></div>
    <div class="value">#{code.upper()}  ·  RGB {red}, {green}, {blue}</div>
  </div>
  <div class="space"></div>
  {bands}
  <div class="gap"></div>
  <p>{choices}</p>
  <div class="space"></div>
  <p>{hint}</p>
</body></html>""".encode()


class Sample(BaseHTTPRequestHandler):
    timeout = 2

    def do_GET(self):
        if self.path == "/":
            self.send_response(302)
            self.send_header("Location", "/swatch")
            body = b""
        elif self.path == "/swatch" or self.path in SWATCHES:
            self.server.count += 1
            body = document(self.server.count, SWATCHES.get(self.path))
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
        else:
            self.send_error(404)
            return
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main():
    directory = Path(__file__).resolve().parent
    launcher = directory / "photon"
    if directory.name == "examples" and not launcher.is_file():
        launcher = directory.parent / "photon"
    with HTTPServer(("127.0.0.1", 0), Sample) as server:
        server.count = 0
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            return subprocess.call([launcher, "loopback", f"http://127.0.0.1:{server.server_port}/"])
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    raise SystemExit(main())
