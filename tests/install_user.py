# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise Photon installation, refusal, upgrade and rollback in a disposable home."""

import argparse
from pathlib import Path
import subprocess
import tempfile


PROJECT = Path(__file__).resolve().parents[1]
APP = "org.anomalous.photon"
PACKAGE = "anomalous-photon"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def exercise(home, deb):
    local = home / ".local"
    share = local / "share"
    current = local / "opt" / PACKAGE
    launcher = local / "bin/photon"
    desktop = share / "applications" / f"{APP}.desktop"
    icon = share / "icons/hicolor/scalable/apps" / f"{APP}.svg"
    env = dict(PATH="/usr/sbin:/usr/bin:/sbin:/bin", HOME=home, XDG_CONFIG_HOME=home / ".config",
               XDG_CACHE_HOME=home / ".cache", XDG_DATA_HOME=share,
               XDG_STATE_HOME=local / "state", XDG_RUNTIME_DIR=home / "runtime")
    for key, path in env.items():
        if key.startswith("XDG_"):
            path.mkdir(mode=0o700, parents=True)

    def run(*args, refuse=False):
        result = subprocess.run(args, cwd=home, env=env, text=True, capture_output=True, timeout=45)
        require((result.returncode > 0) if refuse else (result.returncode == 0),
                f"Unexpected exit {result.returncode} for {args}\n{result.stdout}{result.stderr}")
        return result.stdout.strip()

    def install(package, refuse=False):
        run(PROJECT / "photon", "install-user", package, refuse=refuse)

    def version(root):
        return run("dpkg-query", "--admindir=" + str(root / "var/lib/dpkg"), "-W", "-f=${Version}", PACKAGE)

    defaults = home / ".config/mimeapps.list"
    saved = {defaults: "[Default Applications]\nx-scheme-handler/https=existing.desktop;\n",
             share / APP / "profiles/Personal/bookmarks.json": "[]\n",
             local / "state/photon/session.photon": "Saved workspaces\n"}
    for path, value in saved.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value)

    launcher.parent.mkdir(parents=True)
    launcher.symlink_to(home / "absent")
    install(deb, refuse=True)
    require(launcher.readlink() == home / "absent" and not current.exists(), "Replaced a dangling link")
    launcher.unlink()
    desktop.parent.mkdir(parents=True, exist_ok=True)
    desktop.write_text("Existing application\n")
    install(deb, refuse=True)
    require(desktop.read_text() == "Existing application\n" and not current.exists()
            and not launcher.is_symlink() and not icon.is_symlink(), "Partial install over an existing entry")
    desktop.unlink()

    # Stop just before first publication, when all three registrations exist.
    helper = home / "tools/desktop-file-validate"
    helper.parent.mkdir()
    helper.write_text('#!/bin/sh\nkill -INT "$PPID"\n')
    helper.chmod(0o755)
    original_path = env["PATH"]
    env["PATH"] = str(helper.parent) + ":" + original_path
    install(deb, refuse=True)
    env["PATH"] = original_path
    require(not current.exists() and not desktop.exists() and not launcher.is_symlink()
            and not icon.is_symlink(), "Interrupted installation left desktop entries")

    install(deb)
    original = run("dpkg-deb", "-f", deb, "Version")
    first = current.stat().st_ino
    require(version(current) == original and launcher.samefile(current / "usr/bin/photon"), "Wrong install")
    require(icon.samefile(current / "usr" / icon.relative_to(local)), "Wrong local icon")
    run("desktop-file-validate", desktop)
    require(str(launcher) in desktop.read_text(), "Menu entry does not use the local launcher")
    saved[desktop] = desktop.read_text() + "\n# Local customization\n"
    desktop.write_text(saved[desktop])
    links = {p: p.readlink() for p in (launcher, icon)}

    def check_user_files():
        require(run(launcher, "--version") == (PROJECT / "version").read_text().strip(), "Broken launcher")
        for path, value in saved.items():
            require(path.read_text() == value, f"Changed {path}")
        for path, target in links.items():
            require(path.readlink() == target and path.exists(), f"Changed or broken link {path}")

    install(deb, refuse=True)  # Only a strictly newer build may replace this one.

    # Reuse the real payload. Damage a non-executable file without updating its manifest.
    unpacked = home / "package"
    run("dpkg-deb", "-R", deb, unpacked)
    control = unpacked / "DEBIAN/control"
    newer = original + "+test1"
    metadata = control.read_text().replace(f"Version: {original}\n", f"Version: {newer}\n")
    unavailable = home / "missing-library.deb"
    control.write_text(metadata.replace("Depends: ", "Depends: photon-test-missing-library, "))
    run("dpkg-deb", "--root-owner-group", "-Zgzip", "-b", unpacked, unavailable)
    install(unavailable, refuse=True)
    control.write_text(metadata)
    update = home / "new build.deb"
    run("dpkg-deb", "--root-owner-group", "-Zgzip", "-b", unpacked, update)
    (unpacked / "usr/lib" / PACKAGE / "share/field.html").write_text("damaged")
    damaged = home / "damaged.deb"
    run("dpkg-deb", "--root-owner-group", "-Zgzip", "-b", unpacked, damaged)
    install(damaged, refuse=True)
    require(current.stat().st_ino == first and version(current) == original, "Published a damaged update")
    check_user_files()

    install(update)
    previous, = current.parent.glob(f".{PACKAGE}.previous-*")
    second = current.stat().st_ino
    require(second != first and previous.stat().st_ino == first and version(current) == newer,
            "Upgrade did not retain the original installation")
    check_user_files()
    install(deb, refuse=True)
    # The original is a valid installation even when moved outside the private store.
    elsewhere = previous.rename(home / previous.name)
    run(PROJECT / "photon", "rollback-user", elsewhere, refuse=True)
    require(current.stat().st_ino == second and elsewhere.stat().st_ino == first,
            "An older package or an unrelated rollback path displaced the update")
    elsewhere.rename(previous)
    # A damaged current build can still be replaced. A damaged backup cannot.
    page = current / "usr/lib" / PACKAGE / "share/field.html"
    page.write_text("damaged current build")
    run(PROJECT / "photon", "rollback-user", previous)
    require(current.stat().st_ino == first and previous.stat().st_ino == second
            and version(current) == original and version(previous) == newer, "Rollback lost a build")
    check_user_files()
    run(PROJECT / "photon", "rollback-user", previous, refuse=True)
    require(current.stat().st_ino == first, "Swapped back to a damaged build")
    print("Photon per-user install, refusal, update and rollback passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="photon user ") as folder:
        exercise(Path(folder), args.deb.resolve(strict=True))
