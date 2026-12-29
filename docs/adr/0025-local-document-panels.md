# 0025 · Render trusted local documents in workspace panels

Proposed for Linux development on 2026-12-28.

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
