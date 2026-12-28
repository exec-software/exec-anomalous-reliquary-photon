# 0012 · Save selected workspaces as a session

Proposed for the Linux development build on 2026-12-28.

## Problem

A session may contain unrelated work. To save just the workspaces for a
project, Photon currently requires users to close other pages or edit a
plain-text file that contains every address. Both approaches risk losing
work or including private information.

## Decision

Keep Ctrl+S for the whole session. Add **Save workspaces…** to the Session
menu and workspace overview, with Ctrl+Alt+S as its shortcut. Start with
the current workspace checked. Show each workspace’s layout and the full
addresses that would be written. Let the user select one or more, including
empty workspaces. Disable saving when the selection is empty.

Freeze the review when it opens. Bind the selection to that ordered
snapshot, then build a new session from the chosen workspaces with the
same detached copy used for imports. Assign fresh IDs in strip and panel
order. Preserve the theme, free geometry, stacking, folds, Stage and
side-by-side placement. Retain the current workspace when selected and
otherwise activate the first chosen one.

Encode the selection before opening the file chooser. Write only the
reviewed data with the existing atomic writer. Cancelling the chooser
retains the selection. Cancelling the review or saving returns to the
live desktop. Neither action opens a website or changes the working layout.

## Tradeoffs

The review is a point-in-time copy. A page that navigates in the background
may have a newer address by the time the file is saved. The file retains
the existing plain-text session format and its privacy implications.
It contains no form contents, engine history, cookies or grants.

## Verification

Run the Djinn test recipe on the strict VM and native Linux. Check sparse
selections, active fallback, duplicate names, geometry, remapped identities,
malformed masks and independence from the original. Exercise the real
chooser and the packaged launcher. Verify the file omits unselected
addresses and that both live documents retain their in-memory counters.
