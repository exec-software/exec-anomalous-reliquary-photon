# 0025 · Render trusted local documents in workspace panels

Accepted for Linux development on 2026-12-28.

## Problem

The isolated preview closes if a renderer fails. A Linux workspace needs
to retain the other panels and keep responding during a delayed render.
Placing local documents on the desktop must not turn a path or script
permission into a saved address.

## Decision

Add an explicit native `photon panel [--scripts] FILE` command. It opens
a temporary workspace and a local document in the first panel. A native
file chooser can add further documents with scripts disabled. Capture
a bounded in-memory copy for each panel. Restart from that copy and keep
the original script choice. Home, web navigation, closing and session
replacement discard the local document. Saved layouts use a Start page in
its place. No local path or markup is sent to the controls.

Give each render attempt a fresh identity for the lifetime of the shell.
Only accept a checked frame from the matching worker at the requested
width. The Linux broker handles worker requests independently. One
stalled worker cannot hold up the event loop or a sibling's queue.

The native shell connects to a private broker before GTK starts. A small
[Linux startup hook](../../code/linux/channel.rs) marks the two standard
descriptors close-on-exec so web processes cannot inherit the connection.
Normal launches do not open a connection. Djinn links the hook only into
the native shell. The strict VM still exercises the Ny frame checks.

The [broker](../../code/linux/panels.rs) takes a generation number, a
script flag, the exact byte count and viewport width, followed by bytes.
A resize supersedes pending work. Each worker has one response slot.
The shell polls for one result at a time in round-robin order. A terminal
failure retires that generation even during a resize. A layout refusal
can retry at a new width. Closing the socket interrupts reads and reaps
the children. Losing the broker requires a fresh window.

The existing trusted Lambda panel uses a scrollable canvas to draw
validated rectangles and literal glyph runs. Photon owns HTML, script,
style and layout. Only the built-in controls own browser commands.

## Tradeoffs

The workspace still uses the existing WebView host to draw the controls
and canvas. This avoids a second window and retains the shell's gestures.
A native Dimension paint surface remains future work. Local documents
are experimental and do not participate in browser history or recovery.
Keep live sites on the regular WebKit path.

## Verification

Test native and extracted packages on a private display. Put a local
document next to a loopback page, terminate its renderer and verify
that the other panel keeps its page and interaction state. Restart the
document, resize and close the workspace. Check stale frames, malformed
messages, private file handling and ordinary browser regressions.

Run `./photon test-engine` for [frame admission](../../tests/engine_document.ny)
and broker tests. Run `python3 -B tests/document_panels.py` on Linux, then
repeat with `--package DIR`. The test removes the original file, kills a
renderer, stops the next during resize and checks a live counter in the
other panel. Run `python3 -B tests/browser.py` for regular browsing.
