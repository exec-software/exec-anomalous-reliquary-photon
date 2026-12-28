# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Install a trusted local Photon build, or swap back to a retained installation."""

import ctypes
from email.parser import Parser
import fcntl
import os
from pathlib import Path
import shlex
import signal
import shutil
import subprocess
import sys
import tempfile


PACKAGE = "anomalous-photon"
APP = "org.anomalous.photon"
PREVIOUS = f".{PACKAGE}.previous-"
LOCAL = Path.home() / ".local"
DATA = Path(os.environ.get("XDG_DATA_HOME") or LOCAL / "share")
CURRENT = LOCAL / "opt" / PACKAGE
COMMAND = LOCAL / "bin/photon"
ICON = Path("icons/hicolor/scalable/apps") / f"{APP}.svg"
ENTRY = Path("applications") / f"{APP}.desktop"
LINKS = {COMMAND: CURRENT / "usr/bin/photon", DATA / ICON: CURRENT / "usr/share" / ICON}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def check_dependencies(deps):
    require(deps, "Missing package dependencies.")
    control = Path(__file__).parent / "debian/control"
    subprocess.run(["dpkg-checkbuilddeps", "-d", deps, control], check=True)


def identity(root):
    require(root.is_dir() and not root.is_symlink() and root.stat().st_uid == os.getuid(),
            f"Expected a private Photon installation at {root}")
    db = root / "var/lib/dpkg"
    fields = output("dpkg-query", f"--admindir={db}", "-W",
                    "-f=${Package}\t${Status}\t${Architecture}\t${Version}\t${Depends}\\n").split("\t")
    require(len(fields) == 5 and fields[:3] == [PACKAGE, "install ok installed", "amd64"],
            f"Unexpected package database at {db}")
    return fields[3], fields[4]


def verify(root):
    version, deps = identity(root)
    check_dependencies(deps)
    db = root / "var/lib/dpkg"
    subprocess.run(["md5sum", "--check", "--quiet", "--strict", db / f"info/{PACKAGE}.md5sums"],
                   cwd=root, check=True)
    launcher = root / "usr/bin/photon"
    payload = root / "usr/lib" / PACKAGE
    require(launcher.readlink() == Path("../lib") / PACKAGE / "photon"
            and os.access(payload / "lib/photon", os.X_OK)
            and (root / "usr/share" / ICON).is_file()
            and (root / "usr/share" / ENTRY).is_file(), "Incomplete Photon installation.")
    require(output(launcher, "--version") == (payload / "version").read_text().strip(),
            "Photon launcher version mismatch.")
    return version


def stage_package(source, root):
    # Check the very same bytes that dpkg will install. These local builds
    # contain no maintainer scripts and declare only direct host dependencies.
    with tempfile.TemporaryDirectory(dir=root.parent) as folder:
        deb = Path(folder) / "photon.deb"
        shutil.copyfile(source, deb)
        info = Path(folder) / "info"
        subprocess.run(["dpkg-deb", "--control", deb, info], check=True)
        require({p.name for p in info.iterdir()} == {"control", "md5sums"},
                "Only Photon packages without installation scripts are supported.")
        fields = Parser().parsestr((info / "control").read_text())
        require(fields["Package"] == PACKAGE and fields["Architecture"] == "amd64",
                "Expected an amd64 Photon package.")
        deps = fields["Depends"]
        check_dependencies(deps)
        # The private database tracks only Photon. The system database owns
        # the GTK, WebKit and other libraries verified above.
        host = ",".join(part.split()[0] for part in deps.split(","))
        (root / "var/log").mkdir(parents=True)
        subprocess.run(["dpkg", f"--root={root}", "--force-not-root",
                        f"--log={root}/var/log/dpkg.log", f"--ignore-depends={host}",
                        "--install", deb], check=True)
    return verify(root)


def publish(source, exchange):
    # Linux renameat2 never exposes a half-updated directory. On exchange
    # the old installation remains at source, including its dpkg database.
    at_fdcwd, no_replace, swap = -100, 1, 2
    rename = ctypes.CDLL(None, use_errno=True).renameat2
    if rename(at_fdcwd, os.fsencode(source), at_fdcwd, os.fsencode(CURRENT),
              swap if exchange else no_replace):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(source))


def first_install(root):
    desktop = DATA / ENTRY
    template = (root / "usr/share" / ENTRY).read_text()
    require(not any(c in str(COMMAND) for c in '\n\r"\\`$%'), "Unsupported characters in launcher path.")
    text = template.replace("Exec=/usr/bin/photon %u", f'Exec="{COMMAND}" %u')
    text = text.replace("TryExec=/usr/bin/photon", f"TryExec={COMMAND}")
    desktop.parent.mkdir(parents=True, exist_ok=True)
    created = []
    try:
        for link, target in LINKS.items():
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(target)
            created.append(link)
        with desktop.open("x") as entry:
            created.append(desktop)
            entry.write(text)
        subprocess.run(["desktop-file-validate", desktop], check=True)
        publish(root, False)
    finally:
        # A successful no-replace rename consumes root. An interrupt just
        # after that point must leave the published launchers intact.
        if root.exists():
            for path in reversed(created):
                path.unlink()
    if shutil.which("update-desktop-database"):
        subprocess.run(["update-desktop-database", desktop.parent], check=False)


def change(action, path):
    installed = os.path.lexists(CURRENT)
    if installed:
        # A damaged current payload must not prevent a verified rollback.
        current_version, _ = identity(CURRENT)
        for link, target in LINKS.items():
            require(link.is_symlink() and link.readlink() == target, f"Unexpected desktop link at {link}")
        require((DATA / ENTRY).is_file(), "Missing Photon menu entry.")
    if action == "rollback-user":
        require(installed and path.parent == CURRENT.parent and path.name.startswith(PREVIOUS),
                "Choose a retained Photon installation in the same directory.")
        version = verify(path)
        publish(path, True)
        previous = path
    else:
        previous = Path(tempfile.mkdtemp(prefix=PREVIOUS, dir=CURRENT.parent))
        staged = previous.stat()
        try:
            version = stage_package(path, previous)
            if installed:
                require(subprocess.run(["dpkg", "--compare-versions", version, "gt", current_version]).returncode == 0,
                        "Choose a newer build or use rollback-user.")
                publish(previous, True)
            else:
                first_install(previous)
        finally:
            # Never remove an exchanged directory containing the old build.
            if previous.exists() and os.path.samestat(previous.stat(), staged):
                shutil.rmtree(previous)
    print(f"Installed Photon {version} at {CURRENT}")
    if installed:
        print(f"To switch back, run ./photon rollback-user {shlex.quote(str(previous))}")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        require(len(sys.argv) == 3 and sys.argv[1] in {"install-user", "rollback-user"},
                "Use ./photon install-user FILE.deb or ./photon rollback-user PREVIOUS_DIRECTORY")
        require(os.getuid() != 0, "Run the per-user installer as your own user.")
        require(LOCAL.is_absolute() and DATA.is_absolute(), "Use absolute HOME and XDG_DATA_HOME paths.")
        CURRENT.parent.mkdir(parents=True, exist_ok=True)
        lock = os.open(CURRENT.parent, os.O_DIRECTORY)
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        change(sys.argv[1], Path(os.path.abspath(sys.argv[2])))
    except KeyboardInterrupt:
        sys.exit("Photon — Installation interrupted.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Photon — {error}")
