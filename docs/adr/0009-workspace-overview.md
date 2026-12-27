# 0009 · Find live panels and add saved workspaces

Accepted for the Linux development build on 2026-12-27.

## Problem

A panel hidden under another page or on a different workspace is hard
to find. Opening a saved layout also forces the user to give up live
pages, including form input that an address file cannot represent.

## Decision

Show all desks in the trusted field on Ctrl+E. Draw their arrangements
from the same rectangles, stacking order, fold and presentation state
that position the real views. Use names and page addresses for local
filtering. Never query a search provider or capture website pixels for
this view. A jump resolves a live panel by identity, even across desks.

Review saved workspaces with the same layout diagrams and full addresses.
Allow any nonempty selection to be added as new tabs. Keep the existing
theme and mounted documents. Remap workspace, panel, Stage and pair IDs
on a detached copy. Check both limits and reserve local frames before
publishing the addition. Load only the selected addresses after approval.
Keep whole-session replacement a separate, confirmed action. The portable
session file format and Anomalous page declaration stay unchanged.

## Tradeoffs

Diagrams preserve the layout without reading remote content, but pages
with similar addresses can look alike. Imported pages make fresh visits
in the same temporary browser session. Adding a copy consumes capacity.
A complete file can still be opened by replacing the current session.

## Verification

Run the composition tests on native Linux and the strict VM. Check sparse
and duplicate names, remapped identities, selection, limits and failure
without mutation. In the GUI, filter across desktops, jump to a covered
panel, move a panel and switch back. Add one saved desk while leaving
another unchecked. Verify that the original document keeps its state and
only selected pages load. Cancel and replace must remain distinct paths.
