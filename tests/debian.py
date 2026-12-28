# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Check a locally built Photon .deb without installing it on the host."""

import argparse
from configparser import ConfigParser
from email.parser import Parser
import hashlib
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from queue import Queue
import re
import subprocess
import sys
import tempfile
import threading
import time

from browser import Fixture, ROOT, on_display, xdo


APP = "org.anomalous.photon"
PACKAGE = "anomalous-photon"
ENTRY = Path("applications") / f"{APP}.desktop"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def check_package(deb, root):
    control = Parser().parsestr(subprocess.check_output(["dpkg-deb", "-f", deb], text=True))
    require(control["Package"] == PACKAGE and control["Architecture"] == "amd64", "Wrong package or platform")
    release = (ROOT / "version").read_text().strip()
    base = re.sub(r"^v(\d+)", r"\1.0", release).replace("-rc.", "~rc")
    require(re.fullmatch(re.escape(base) + r"(?:[+-].+)?", control["Version"]), "Wrong Debian release")
    deps = {d.split()[0]: d.strip() for d in control["Depends"].split(",")}
    for name in ("libc6", "libgtk-4-1", "libwebkitgtk-6.0-4"):
        require(name in deps, f"Missing runtime dependency {name}")
    minimum = re.fullmatch(r"libwebkitgtk-6.0-4 \(>= ([^)]+)\)", deps["libwebkitgtk-6.0-4"])
    require(minimum, "Missing WebKitGTK version constraint")
    subprocess.run(["dpkg", "--compare-versions", minimum[1], "ge", "2.44"], check=True)

    subprocess.run(["dpkg-deb", "--raw-extract", deb, root], check=True)
    usr = root / "usr"
    sums = (root / "DEBIAN/md5sums").read_text().splitlines()
    actual = [f"{hashlib.md5(path.read_bytes(), usedforsecurity=False).hexdigest()}  {path.relative_to(root)}"
              for path in usr.rglob("*") if path.is_file() and not path.is_symlink()]
    require(sorted(sums) == sorted(actual), "Incomplete or incorrect package checksums")
    payload = usr / "lib" / PACKAGE
    launcher = usr / "bin/photon"
    require(launcher.readlink() == Path("../lib") / PACKAGE / "photon", "Wrong launcher link")
    require(os.access(payload / "lib/photon", os.X_OK), "Native Photon is not executable")
    reported = subprocess.check_output([launcher, "--version"], text=True, timeout=10)
    require(reported.strip() == release, "Wrong launcher version")
    for name in ("lib/photon", "lib/libnilwebview.so", "share/field.html", "share/photon.nildata",
                 "notice.md", "license", "contributors.md", "readme.md", "share/licenses/nil",
                 "share/licenses/web", "share/licenses/webview", "share/licenses/dimension"):
        require((payload / name).stat().st_size, f"Empty package file {name}")
    docs = usr / "share/doc" / PACKAGE
    require((docs / "copyright").read_bytes() == (payload / "license").read_bytes(), "Wrong copyright notice")
    require((docs / "README.md").samefile(payload / "readme.md"), "Broken installed guide link")
    icon = usr / "share/icons/hicolor/scalable/apps" / f"{APP}.svg"
    original = (ROOT / "code/photon.svg").read_bytes()
    require(icon.read_bytes() == (payload / "share/photon.svg").read_bytes() == original, "Wrong desktop icon")
    entry = usr / "share" / ENTRY
    subprocess.run(["desktop-file-validate", entry], check=True)
    desktop = ConfigParser(interpolation=None)
    desktop.read(entry)
    fields = desktop["Desktop Entry"]
    require("WebBrowser" in fields["Categories"].split(";"), "Missing browser category")
    for key, value in {"Name": "Photon", "Type": "Application", "Icon": APP, "Exec": "/usr/bin/photon %u",
                       "TryExec": "/usr/bin/photon", "StartupWMClass": "photon", "Terminal": "false"}.items():
        require(fields[key] == value, f"Unexpected desktop entry {key}")
    require(set(fields["MimeType"].rstrip(";").split(";")) == {"x-scheme-handler/http", "x-scheme-handler/https"},
            "Unexpected desktop URL handlers")
    print(f"Photon Debian package {control['Version']} passed", flush=True)
    return usr


def run_in_xvfb():
    # Relocate only the system command in a copy of the real desktop entry.
    # Resolve it through the extracted bin directory on this private desktop.
    usr = Path(sys.argv[1])
    entry = Path(os.environ["XDG_DATA_HOME"]) / ENTRY
    entry.parent.mkdir(parents=True, exist_ok=True)
    entry.write_text((usr / "share" / ENTRY).read_text().replace("/usr/bin/photon", "photon"))
    os.environ["PATH"] = str(usr / "bin") + os.pathsep + os.environ["PATH"]
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.events = Queue()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = f"http://127.0.0.1:{server.server_port}/other"
            subprocess.run(["gtk-launch", APP, url], check=True, timeout=10)
            window = xdo("search", "--sync", "--onlyvisible", "--limit", "1", "--name", "^Photon$")
            pid = xdo("getwindowpid", window)
            exe = Path("/proc") / pid / "exe"
            require(exe.samefile(usr / "lib" / PACKAGE / "lib/photon"), "Launched a different Photon")
            for path in ("/other", "/ready/other"):
                require(server.events.get(timeout=20) == path, f"Expected {path} from the launched page")
            xdo("windowfocus", "--sync", window, "key", "ctrl+q")
            deadline = time.monotonic() + 10
            while exe.exists() and time.monotonic() < deadline:
                time.sleep(0.1)
            require(not exe.exists(), "Photon did not exit after Ctrl+Q")
        finally:
            server.shutdown()
            thread.join()
    print("Photon desktop launch, page rendering and quit passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=Path)
    parser.add_argument("--gui", action="store_true", help="launch the extracted desktop entry under Xvfb")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="photon deb ") as folder:
        prefix = check_package(args.deb.resolve(strict=True), Path(folder) / "root")
        if args.gui:
            # Reuse the browser suite's private X display, home and XDG directories.
            sys.argv[1:] = ["--package", str(prefix)]
            on_display("debian")
