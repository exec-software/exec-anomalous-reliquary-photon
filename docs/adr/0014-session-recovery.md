# 0014 · Offer to recover the previous desktop

Proposed for the Linux development build on 2026-12-28.

## Problem

Using Photon every day exposes a gap between a manual session export and
the desktop that was actually open when the browser stopped. Losing that
layout interrupts work. Silently storing browsing addresses or revisiting
sites when Photon starts carries a privacy cost.

## Decision

Offer **Session recovery** in the Session menu. Keep it off until the user
chooses **Turn on** after reading what Photon saves. Use Dimension's
portable settings store for the preference and its exclusive writer lock.
Keep one private companion file in the Linux state directory. Use the
existing Photon session format and durable same-directory publication.

Coalesce changes, skip identical snapshots and flush before a normal
exit. Use only committed layout geometry and the current page addresses.
A failed encode keeps the last usable snapshot. Never save cookies, form
contents, history, permission grants or WebView handles.

On a normal launch, validate and show the previous desktop with the saved
addresses. Only **Continue session** mounts the saved websites. **Not now**,
Escape and quitting from the review preserve the copy. A competing window,
a launch with a specific address or search, and confirmation mode must
leave it alone. Turning recovery off clears the managed session copy.
Keep manually saved files separate.

## Tradeoffs

A crash can lose changes after the last successful write. The file has
owner-only access but remains plain text. Recovery makes fresh visits.
It cannot replay prior requests or reproduce a page's in-memory state.
The Linux host owns paths and lifecycle. Anomalous can supply its own
storage while exercising the same workspace model and review flow.

## Verification

Use isolated profiles and loopback sites on native Linux, the strict NIL
VM and the relocated package. Check the off state, lock contention,
file permissions, failed writes, delayed approval, normal exit, forced
termination, cancellation, restoration and clearing. Confirm the recovered
layout and theme, and check the server sees no visit before approval.
