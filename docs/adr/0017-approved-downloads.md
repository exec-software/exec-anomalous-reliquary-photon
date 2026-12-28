# 0017 · Review downloads on the Linux desktop

Accepted for the Linux development build on 2026-12-28.

## Problem

WebKit can turn a visit into a download after a redirect or form submission.
A separate HTTP client would lose the original request and its website
session. Allowing the engine's default destination would let a site choose
when Photon writes a file.

## Decision

Enable the optional NIL WebView download extension on each ordinary
browser panel after Ready. Leave the trusted controls and confirmation
mode on their existing embedded policy. A download becomes a request in
Photon's trusted Downloads view. Show its source, suggested name, status
and available size. Keep control of the keyboard with the current user
task until the user opens the view. Require **Save as…** and a native
file chooser before supplying a destination. Never run or open a file.

Bind each choice to the originating WebView, transfer and window-local
row ID. Recheck the live transfer when the chooser returns. Restrict
destinations to new files outside the managed profile and recovery
trees. Keep the original WebKit request throughout. The provider stages
received bytes privately beside the selected path and publishes a
complete file without replacing an existing entry. Cancel and clean up
when the owning WebView closes.

Allow one transfer per mounted view. Keep up to 32 rows in memory,
evicting only finished entries. Require real directory components and
private permissions. Drain updates before close so that a completed save
stays marked as saved even if another panel dispatched the event.
Clearing the list, a website profile or session recovery leaves saved
files intact. A saved workspace carries no approval or pending
transfer. The Anomalous host will need its own destination grant.

## Tradeoffs

Keeping the transfer with its view makes cancellation predictable, but
closing a panel or replacing a session can interrupt a save. A normal
quit can clean up partial files. A crash or forced stop can leave staging
data on disk. This version does not resume interrupted transfers. The
file chooser approves a local path, not the safety of its contents.

## Verification

Use private Xvfb displays, disposable profiles and a loopback HTTP server.
Check an attachment, original request identity, cancellation, refusal to
overwrite, progress, binary contents, continued use of the source page
and cleanup. Run `./photon smoke` and `python3 -B tests/downloads.py` on
the paired SDK, then repeat the GUI checks with a relocated Linux package.
