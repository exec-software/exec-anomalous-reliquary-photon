# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Verify confinement and renderer failure handling in a private Linux preview."""

from contextlib import suppress
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

from browser import ROOT, on_display, xdo
from engine import BUILD


def renderer_pid(parent):
    # The broker launches the worker on a separate thread. Inspect all tasks
    # and match the explicit role and parent before opening a signal handle.
    workers = set()
    for children in Path(f"/proc/{parent}/task").glob("*/children"):
        with suppress(FileNotFoundError):
            for pid in children.read_text().split():
                args = Path(f"/proc/{pid}/cmdline").read_bytes().rstrip(b"\0").split(b"\0")
                if len(args) == 5 and args[1] == b"--worker" and args[-1] == str(parent).encode():
                    workers.add(int(pid))
    if len(workers) != 1:
        raise AssertionError(f"Expected one page worker for {parent}, got {workers}")
    return workers.pop()


def check_worker(worker, parent):
    fields = dict(line.split(":", 1) for line in (worker / "status").read_text().splitlines())
    for key, value in {"PPid": parent, "NoNewPrivs": 1, "Seccomp": 2}.items():
        if int(fields[key]) != value:
            raise AssertionError(f"Unexpected worker {key} = {fields[key].strip()}")
    limits = (worker / "limits").read_text().splitlines()
    for name, cap in (("Max cpu time", 8), ("Max address space", 384 * 1024 * 1024),
                      ("Max file size", 0), ("Max core file size", 0), ("Max open files", 0)):
        row = next(line for line in limits if line.startswith(name))
        soft, hard = row[len(name):].split()[:2]
        if any(not value.isdecimal() or int(value) > cap for value in (soft, hard)):
            raise AssertionError(f"Worker exceeded its {name} limit: {row}")


def exercise(command, source, fault):
    env = dict(os.environ, ALSA_CONFIG_PATH="/dev/null", LIBGL_ALWAYS_SOFTWARE="1",
               NILWEBVIEW_PROVIDER="/nonexistent/libnilwebview.so")
    with subprocess.Popen([command, "preview", "--scripts", source], env=env,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as app:
        handle = None
        verified = False
        try:
            win = xdo("search", "--sync", "--onlyvisible", "--pid", str(app.pid),
                      "--name", "^Photon")
            xdo("windowfocus", "--sync", win)
            pid = renderer_pid(app.pid)
            handle = os.pidfd_open(pid)
            worker = Path(f"/proc/{pid}")
            check_worker(worker, app.pid)
            verified = True
            start = time.monotonic()
            if fault:
                # An idle preview needs no worker traffic. Force a new frame.
                signal.pidfd_send_signal(handle, fault)
                xdo("windowsize", win, "420", "400")
            else:
                xdo("key", "Escape")
            output, errors = app.communicate(timeout=12)
            if output or app.returncode != (1 if fault else 0) or (fault and not errors):
                raise AssertionError(f"{fault} returned {app.returncode}: {output!r}, {errors!r}")
            if fault == signal.SIGSTOP and time.monotonic() - start < 4.5:
                raise AssertionError("Stopped worker failed before its five-second deadline")
            if worker.exists():
                raise AssertionError(f"Preview left worker {pid} behind")
        finally:
            if handle is not None:
                if verified and worker.exists():
                    with suppress(ProcessLookupError):
                        signal.pidfd_send_signal(handle, signal.SIGKILL)
                os.close(handle)
            if app.poll() is None:
                app.kill()


def run_in_xvfb():
    package = Path(sys.argv[1]) if len(sys.argv) == 2 else None
    command = package / "photon" if package else BUILD / "engine.native"
    source = (package or ROOT / "examples") / "spectrum.html"
    for fault in (signal.SIGKILL, signal.SIGSTOP, None):
        exercise(command, source, fault)
    print("Photon worker confinement, crash, deadline and fresh preview passed", flush=True)


if __name__ == "__main__":
    on_display("engine_worker")
