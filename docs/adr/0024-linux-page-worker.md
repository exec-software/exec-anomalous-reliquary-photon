# 0024 · Confine native Linux page computation

Accepted for Linux development on 2026-12-28.

## Problem

A separate command alone leaves the HTML parser and interpreter with the
user's operating system permissions. The preview needs the display and
fonts. The code processing HTML needs neither. A stuck or broken renderer
must have a bounded lifetime and must never send arbitrary markup to SVG
output.

## Decision

Keep the native command interface and a single installed engine file.
Run the Linux host and a fresh copy of the executable as two processes.
Ny reads a bounded local file in the host. A small Rust adapter supervises
the child, clears its environment, confines it with Linux seccomp and
resource limits, and transfers document bytes only after it signals
readiness. Failure to establish the boundary stops the request.

Keep parsing, DOM mutation, script execution, style and layout in the
worker. Prepare once and send only new widths during a resize. Check each
response against a bounded, versioned rectangle and text format in the
host. Only the host draws glyphs, opens the display or emits SVG.

## Tradeoffs

Djinn compiles Ny to loose NIL and assembles the native object. The
[link step](../../scripts/link-engine.sh) names its C entry `ny_entry`,
compiles a Rust static library and converts the referenced members to a
host object for `nillinker`. This adds Rust and GNU binutils to source
builds. The adapter uses Rust's standard library without external crates. The
VM remains a developer reference for trusted fixtures without process
isolation. The worker still shares the host kernel. This development
milestone does not qualify arbitrary sites, network access or an embedded
panel. Preserve the existing WebKit path and daily installation.

## Verification

Run `./photon test-engine`, `python3 -B tests/engine_preview.py` and
`python3 -B tests/engine_worker.py`. The [guide](../engine.md#linux-worker)
lists the resource budgets and native runtime requirements.

Compare native and VM output and preview pixels at multiple widths.
Reject malformed or excessive frames and partial responses. Measure
worker restrictions, termination and cleanup. Exercise the installed
launcher with a private display and verify that rendering still works
after a failed worker. Keep the previous Debian build available.
