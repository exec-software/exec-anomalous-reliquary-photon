# 0020 · Reopen closed panels in their workspaces

Accepted for the Linux development build on 2026-12-28.

## Problem

Closing a panel discards both the page and its position on the free
desktop. Replacing the entire session to recover one address interrupts
the other live pages. Linux also used the familiar browser shortcut for
reopening a closed tab to rearrange every panel.

## Decision

Keep the twelve most recently closed website panels in memory for this
window. Record a validated, committed HTTP or HTTPS address, workspace
identity and the last free rectangle. Give each entry a separate serial.
Ignore empty start pages, failed visits and pending destinations. Release
the WebView on close as before. Do not store form data, engine history,
permissions, download approvals, handles or unsubmitted edits.

Offer **Recently closed** on **Ctrl+Shift+H** for review, individual
reopening, removal and clearing. **Ctrl+Shift+T** on the desktop reopens the newest entry.
Move **Tile panels** to **Ctrl+Alt+G** and keep its toolbar button.
Keep global reopening inactive while reviewing another choice.

When closing the selected panel from the keyboard or menu, first move
GTK focus to the persistent toolbar. Detaching a focused website can
otherwise lose the next shortcut during teardown. The toolbar remains
mounted even when the workspace becomes empty.

Return to the original workspace by identity, even after a rename or
reorder. Open an unfolded panel in front at its stored rectangle with a
fresh identity. Reserve the new view before changing selection or
consuming the entry. Make one fresh visit in the current browsing mode.
Closing a workspace clears its entries. Replacing the session or quitting
discards the list. Adding workspaces leaves it intact.

## Tradeoffs

An address can contain private information. Keep the list out of session
files, recovery and bookmarks. Reopening a form result visits its address
without replaying a POST. A new visit can fail or return different content.
Moving the Tile shortcut requires updating existing keyboard habits.

## Verification

Exercise entry validation, eviction, geometry, stale selections and
workspace cleanup under Djinn on the VM and native Linux. Use a loopback
server and private Xvfb displays to close by button and keyboard, switch
workspaces, reopen in reverse order and check live page identity and
position. Send Close and New back to back on a full desk. Verify that
cycling back from the new start page focuses the previous website.
Check capacity refusal, later retry, review, clearing and
the new Tile shortcut. Test an overview close, a whole replacement that
reuses workspace IDs and a selective import. Repeat the browsing checks
on the Linux package.

Run `.execute/djinn.an test` and the Linux suites
[reopen](../../tests/reopen.py), [recent](../../tests/recent.py),
[sessions](../../tests/sessions.py) and [capacity](../../tests/capacity.py).
Use `--package` with the extracted launcher directory for the latter four.
