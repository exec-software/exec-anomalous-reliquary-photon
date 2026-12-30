# 0028 · Dispatch clicks inside a scripted local document

Accepted for Linux development on 2026-12-29.

## Problem

Photon runs a small JavaScript subset while preparing a trusted local
document. A button needs to update that same DOM, keep its state through
reflow and remain bound to the exact layout the user saw. Replaying the
original script on each click would discard state and repeat side effects.

## Decision

In a local panel opened with `--scripts`, allow a button to register a
click listener using a zero-argument arrow block. Its bindings and DOM
handles stay in the restricted worker. A dispatch runs handlers in order
and recomputes styles and layout. A failure retires the worker before
the panel can publish a partial result. Restart uses the original snapshot.

On an `events WIDTH` layout the worker may prefix P1 with a B1 table.
It carries a revision and grouped paint indices for visible button text.
Only the shell supplies controls. A press identifies one panel generation,
width, revision and group. The broker can accept that revision once.
It relays a numeric click to the same worker and continues servicing
other panels. A resize may supersede the resulting paint but must preserve
the accepted mutation. A new layout gets a fresh revision.

Keep ordinary file panels, standalone paint output and script-free
network previews on their existing paths. A handler has no host calls,
network permission or source of input beyond the approved gesture.

## Tradeoffs

This first event path supports button text and target listeners. Other
events, form submission, propagation, timers and arbitrary functions
remain outside the grammar. Coalescing rapid clicks while waiting for a
new frame avoids replaying a stale target. Detached nodes and replacement
text count against the existing per-document budgets.

## Verification

Check repeated clicks with captured state and fresh callback locals in
both NIL execution routes. Test disabled and detached controls, invalid
callbacks, stale and repeated messages, reflow and a failure after a
mutation. On a private display use a mouse and keyboard, check the same
worker across clicks and resize, restart from a fresh state, and repeat
with scripting disabled. Run `./photon test-engine` for the headless
checks, then `python3 -B tests/event_panels.py` with the full kit.
Run the network and local document regressions
and exercise an extracted package.
